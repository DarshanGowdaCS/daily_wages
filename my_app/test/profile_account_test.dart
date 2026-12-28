import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:zludo/account_api.dart';
import 'package:zludo/account_ui.dart';
import 'package:zludo/app_state.dart';
import 'package:zludo/main.dart';
import 'package:zludo/models.dart';
import 'package:zludo/photo_picker.dart';
import 'package:zludo/profile_widgets.dart';
import 'package:zludo/session_store.dart';
import 'package:zludo/store_billing.dart';
import 'package:zludo/subscription_api.dart';

const _unavailable =
    'This service is not available yet. Please try again later.';

class _Api extends UnavailableAccountApi {
  _Api();

  Object? failWith;
  int signOutCalls = 0;
  bool removeOk = false;
  bool uploadOk = false;
  bool consentOk = false;
  bool phoneOk = false;
  DeletionStatus? deletion;
  final codes = <String>[];

  OtpChallenge _challenge(String id) => OtpChallenge(
    id: id,
    maskedDestination: '+91 ******3210',
    expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    resendAvailableAt: DateTime.now(),
  );

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (failWith != null) throw failWith!;
  }

  @override
  Future<String> uploadProfilePhoto(
    Uint8List bytes, {
    required String mimeType,
  }) async {
    if (!uploadOk) return super.uploadProfilePhoto(bytes, mimeType: mimeType);
    return 'https://example.test/me.png';
  }

  @override
  Future<void> removeProfilePhoto() async {
    if (!removeOk) return super.removeProfilePhoto();
  }

  @override
  Future<void> setConsent(ConsentKind kind, {required bool granted}) async {
    if (failWith != null) throw failWith!;
    if (!consentOk) return super.setConsent(kind, granted: granted);
  }

  @override
  Future<PhoneChangeStep> beginPhoneChange(String newPhone) async {
    if (failWith != null) throw failWith!;
    if (!phoneOk) return super.beginPhoneChange(newPhone);
    return PhoneChangeStep(
      stage: PhoneChangeStage.currentNumber,
      challenge: _challenge('c1'),
    );
  }

  @override
  Future<PhoneChangeProgress> verifyPhoneChange({
    required String challengeId,
    required String otp,
  }) async {
    codes.add(otp);
    if (failWith != null) throw failWith!;
    if (otp == '0000') {
      throw const AccountApiException(AccountError.invalidOtp, attemptsLeft: 2);
    }
    if (challengeId == 'c1') {
      return PhoneChangeProgress.next(
        PhoneChangeStep(
          stage: PhoneChangeStage.newNumber,
          challenge: _challenge('c2'),
        ),
      );
    }
    return const PhoneChangeProgress.done('9123456780');
  }

  @override
  Future<OtpChallenge> startDeletionVerification() async {
    if (deletion == null) return super.startDeletionVerification();
    return _challenge('d1');
  }

  @override
  Future<String> verifyDeletionOtp({
    required String challengeId,
    required String otp,
  }) async => 'token';

  @override
  Future<DeletionReceipt> requestDeletion({required String reauthToken}) async {
    if (failWith != null) throw failWith!;
    return DeletionReceipt(status: deletion!);
  }
}

class _Picker extends PhotoPicker {
  Object? error;

  @override
  Future<PickedPhoto?> pick(PhotoSource source) async {
    if (error != null) throw error!;
    return PickedPhoto(
      Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0, 0, 0]),
      'image/png',
    );
  }
}

class _Subscription extends DemoSubscriptionApi {
  bool fail = false;
  int calls = 0;
  SubscriptionInfo info = SubscriptionInfo.none;
  List<PaymentRecord> payments = const [];
  List<SubscriptionPeriod> periods = const [];

  @override
  Future<List<PaymentRecord>> paymentHistory() async => payments;

  @override
  Future<List<SubscriptionPeriod>> subscriptionHistory() async => periods;

  @override
  Future<SubscriptionInfo> status() async {
    calls++;
    if (fail) throw const AccountApiException(AccountError.network);
    return info;
  }
}

late _Api _api;
late _Picker _picker;
late MemorySessionStore _store;
late AppState _state;

class _HeldStore implements StoreBillingGateway {
  _HeldStore(this.held);

  final List<StoreReceipt> held;
  final finished = <String>[];

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<StoreReceipt> buy(String productId) => throw UnimplementedError();

  @override
  Future<void> finish(StoreReceipt receipt) async =>
      finished.add(receipt.token);

  @override
  Future<List<StoreReceipt>> unfinished() async => held;
}

class _RestoringSubscription extends _Subscription {
  final answers = <String, RestoreResult>{};
  final sent = <String>[];

  @override
  Future<RestoreResult> restoreStorePurchase(StoreReceipt receipt) async {
    sent.add(receipt.token);
    return answers[receipt.token] ?? RestoreResult.none;
  }
}

class _InboxSubscription extends _Subscription {
  Inbox inbox = Inbox.empty;
  int marked = 0;
  bool inboxFails = false;

  @override
  Future<Inbox> notifications() async {
    if (inboxFails) throw const AccountApiException(AccountError.network);
    return inbox;
  }

  @override
  Future<void> markNotificationsRead() async {
    marked++;
    inbox = Inbox(items: inbox.items, unread: 0);
  }
}

Future<void> _open(
  WidgetTester tester, {
  UserRole role = UserRole.worker,
  SubscriptionApi? subscriptionApi,
  StoreBillingGateway? storeBilling,
}) async {
  _api = _Api();
  _picker = _Picker();
  photoPicker = _picker;
  _store = MemorySessionStore();
  _state =
      AppState(
          store: _store,
          accountApi: _api,
          subscriptionApi: subscriptionApi,
          storeBilling: storeBilling,
        )
        ..signIn('+91 9876543210')
        ..setRole(role)
        ..setLanguage(AppLanguage.english);
  if (role == UserRole.business) _state.locationOffered = true;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ZludoApp(state: _state));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byIcon(
      role == UserRole.business ? Icons.business : Icons.account_circle,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

Future<void> _enterCode(WidgetTester tester, String code) async {
  await tester.enterText(find.byKey(const Key('otp_field')), code);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Verify'));
  await tester.pumpAndSettle();
}

/// Removes the screen so no countdown timer is left running.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
}

void main() {
  group('business profile', () {
    testWidgets('loads plan and contact entitlement from the API', (
      tester,
    ) async {
      final api = _Subscription()
        ..info = SubscriptionInfo(
          SubscriptionState.active,
          planName: 'Enterprise',
          expiresAt: DateTime(2030, 1, 1),
          contactsRemaining: 7,
        );
      await _open(tester, role: UserRole.business, subscriptionApi: api);
      expect(api.calls, greaterThan(0));
      expect(find.text('Enterprise'), findsOneWidget);
      expect(find.textContaining('Valid until'), findsOneWidget);
      expect(find.text('7 contacts left'), findsOneWidget);
      expect(find.text('Subscription Plans'), findsOneWidget);
    });

    testWidgets('reports a subscription load error and retries', (
      tester,
    ) async {
      final api = _Subscription()..fail = true;
      await _open(tester, role: UserRole.business, subscriptionApi: api);
      expect(find.text('Unable to load subscription'), findsOneWidget);
      expect(find.text('No active subscription'), findsNothing);
      api.fail = false;
      await _tapVisible(tester, find.text('Unable to load subscription'));
      expect(find.text('No active subscription'), findsOneWidget);
    });

    testWidgets('My Subscription lists payments, plan history and terms', (
      tester,
    ) async {
      final api = _Subscription()
        ..info = SubscriptionInfo(
          SubscriptionState.active,
          planName: 'Enterprise',
          expiresAt: DateTime(2030, 1, 1),
          contactsRemaining: 7,
          daysRemaining: 20,
        )
        ..payments = [
          PaymentRecord(
            id: 'p1',
            planName: 'Enterprise',
            amountInr: 499,
            status: 'partially_refunded',
            createdAt: DateTime(2026, 1, 2),
            refundedAmountInr: 100,
          ),
          const PaymentRecord(
            id: 'p2',
            planName: 'Monthly',
            amountInr: 199,
            status: 'failed',
          ),
        ]
        ..periods = const [
          SubscriptionPeriod(
            id: '1',
            planName: 'Monthly',
            status: 'refunded',
            contactsUsed: 1,
            contactsLimit: 5,
          ),
        ];
      await _open(tester, role: UserRole.business, subscriptionApi: api);
      await _tapVisible(tester, find.text('My Subscription'));
      expect(find.text('Payment History'), findsOneWidget);
      expect(find.text('20 days left'), findsOneWidget);
      expect(find.textContaining('Partly refunded'), findsOneWidget);
      expect(find.textContaining('Failed'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Plan history'), 200);
      expect(find.text('Plan history'), findsOneWidget);
      expect(find.textContaining('never renew automatically'), findsOneWidget);
      expect(find.text('Restore purchases'), findsOneWidget);
      expect(find.textContaining('Google Play'), findsOneWidget);
      final before = api.calls;
      await _tapVisible(tester, find.text('Restore purchases'));
      expect(api.calls, greaterThan(before));
      expect(
        find.text('Subscription refreshed from the server.'),
        findsOneWidget,
      );
    });

    testWidgets('My Subscription says so when there are no payments', (
      tester,
    ) async {
      await _open(tester, role: UserRole.business);
      await _tapVisible(tester, find.text('My Subscription'));
      expect(find.text('No payments yet.'), findsOneWidget);
    });

    testWidgets('Restore sends held store purchases to the server first', (
      tester,
    ) async {
      const a = StoreReceipt(
        platform: 'google_play',
        productId: 'p',
        token: 'applied',
      );
      const b = StoreReceipt(
        platform: 'google_play',
        productId: 'p',
        token: 'known',
      );
      const c = StoreReceipt(
        platform: 'google_play',
        productId: 'p',
        token: 'refused',
      );
      final api = _RestoringSubscription()
        ..answers['applied'] = RestoreResult.restored
        ..answers['known'] = RestoreResult.known;
      final store = _HeldStore([a, b, c]);
      await _open(
        tester,
        role: UserRole.business,
        subscriptionApi: api,
        storeBilling: store,
      );
      await _tapVisible(tester, find.text('My Subscription'));
      await _tapVisible(tester, find.text('Restore purchases'));
      expect(api.sent, ['applied', 'known', 'refused']);
      // Only what the server accepted is finished in the store.
      expect(store.finished, ['applied', 'known']);
      expect(
        find.text('Your purchase was found and your plan is now active.'),
        findsOneWidget,
      );
    });

    testWidgets('Restore without a store only refreshes from the server', (
      tester,
    ) async {
      final api = _RestoringSubscription();
      await _open(tester, role: UserRole.business, subscriptionApi: api);
      await _tapVisible(tester, find.text('My Subscription'));
      await _tapVisible(tester, find.text('Restore purchases'));
      expect(api.sent, isEmpty);
      expect(
        find.text('Subscription refreshed from the server.'),
        findsOneWidget,
      );
    });

    testWidgets('Notifications shows what happened and marks it read', (
      tester,
    ) async {
      final api = _InboxSubscription()
        ..inbox = Inbox(
          unread: 2,
          items: [
            AppNotification(
              id: 'n1',
              kind: 'payment_succeeded',
              createdAt: DateTime(2026, 1, 2),
              data: const {'planName': 'Monthly', 'amountInr': 199},
            ),
            AppNotification(
              id: 'n2',
              kind: 'subscription_expiring',
              createdAt: DateTime(2026, 1, 3),
              data: const {
                'planName': 'Monthly',
                'expiresAt': '2026-01-05T10:00:00.000',
              },
              read: true,
            ),
            const AppNotification(
              id: 'n3',
              kind: 'from_a_newer_server',
              createdAt: null,
            ),
          ],
        );
      await _open(tester, role: UserRole.business, subscriptionApi: api);
      expect(find.text('2 new'), findsOneWidget);
      await _tapVisible(tester, find.text('Notifications'));
      expect(
        find.text('Payment of ₹199 received. Monthly is active.'),
        findsOneWidget,
      );
      expect(find.textContaining('Monthly ends on 5 Jan 2026'), findsOneWidget);
      expect(find.textContaining('newer'), findsNothing);
      expect(api.marked, 1);
    });

    testWidgets('Notifications says so when the inbox is empty', (
      tester,
    ) async {
      await _open(tester, role: UserRole.business);
      await _tapVisible(tester, find.text('Notifications'));
      expect(find.text('No notifications yet.'), findsOneWidget);
    });

    testWidgets('Notifications reports a load error and retries', (
      tester,
    ) async {
      final api = _InboxSubscription()..inboxFails = true;
      await _open(tester, role: UserRole.business, subscriptionApi: api);
      await _tapVisible(tester, find.text('Notifications'));
      expect(find.text('Retry'), findsOneWidget);
      api.inboxFails = false;
      await _tapVisible(tester, find.text('Retry'));
      expect(find.text('No notifications yet.'), findsOneWidget);
    });

    testWidgets('shows unlimited contacts when the API has no limit', (
      tester,
    ) async {
      final api = _Subscription()
        ..info = const SubscriptionInfo(SubscriptionState.active);
      await _open(tester, role: UserRole.business, subscriptionApi: api);
      expect(find.text('Unlimited worker contacts'), findsOneWidget);
    });

    testWidgets('privacy does not offer worker contact sharing', (
      tester,
    ) async {
      await _open(tester, role: UserRole.business);
      await _tapVisible(tester, find.text('Manage Privacy & Consent'));
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Privacy Policy'), findsOneWidget);
    });

    testWidgets('uses the common header and account settings', (tester) async {
      await _open(tester, role: UserRole.business);

      final header = tester.widget<ProfileHeader>(find.byType(ProfileHeader));
      expect(header.name, _state.businessName);
      expect(header.phone, _state.phone);
      expect(header.onEditPhoto, isNotNull);
      expect(header.onEditProfile, isNotNull);
      expect(find.byType(SettingsSection), findsWidgets);
      for (final label in [
        'Edit Profile',
        'Change Mobile Number',
        'Change Language',
        'Privacy Policy',
        'Manage Privacy & Consent',
        'Delete Account',
        'Help & Support',
        'Logout',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('🚪 LOG OUT'), findsNothing);
    });

    testWidgets('changes the phone only after both verifications', (
      tester,
    ) async {
      await _open(tester, role: UserRole.business);
      _api.phoneOk = true;
      await _tapVisible(tester, find.text('Change Mobile Number'));
      await tester.enterText(find.byType(TextField), '9123456780');
      await tester.pump();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      expect(find.text('Verify your current number'), findsOneWidget);

      await _enterCode(tester, '1234');
      expect(find.text('Verify your new number'), findsOneWidget);
      expect(_state.phone, '+91 9876543210');
      await _enterCode(tester, '1234');
      expect(_state.phone, contains('9123456780'));
      expect(_api.codes, ['1234', '1234']);
      expect(find.text('Your mobile number has been updated.'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('saves the selected language', (tester) async {
      await _open(tester, role: UserRole.business);
      await _tapVisible(tester, find.text('Change Language'));
      await tester.tap(find.text('हिन्दी'));
      await tester.pumpAndSettle();
      expect(_state.language, AppLanguage.hindi);

      final restored = AppState(store: _store);
      await restored.restore();
      expect(restored.language, AppLanguage.hindi);
    });

    testWidgets('uploads a profile picture through the shared avatar', (
      tester,
    ) async {
      await _open(tester, role: UserRole.business);
      _api.uploadOk = true;
      await tester.tap(find.byType(ProfileAvatar).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose from gallery'));
      await tester.pumpAndSettle();
      expect(_state.avatarUrl, 'https://example.test/me.png');
      expect(find.text('Profile picture updated'), findsOneWidget);
    });

    testWidgets('lists business data affected by deletion', (tester) async {
      await _open(tester, role: UserRole.business);
      await _tapVisible(tester, find.text('Delete Account'));
      expect(find.text('Data that will be affected'), findsOneWidget);
      expect(find.text('Profile picture'), findsOneWidget);
      expect(find.text('Subscription details'), findsOneWidget);
      expect(find.text('Selected skills'), findsNothing);
      expect(find.text('Availability information'), findsNothing);
      expect(_state.isSignedIn, isTrue);
    });

    testWidgets('discloses subscription cancellation and refunds', (
      tester,
    ) async {
      await _open(tester, role: UserRole.business);
      await _tapVisible(tester, find.text('Delete Account'));
      expect(
        find.textContaining('Subscription cancellation and refunds'),
        findsOneWidget,
      );
      expect(_state.isSignedIn, isTrue);
    });
  });

  group('change mobile number', () {
    testWidgets('verifies both numbers before the phone changes', (
      tester,
    ) async {
      await _open(tester);
      _api.phoneOk = true;
      await _tapVisible(tester, find.text('Change Mobile Number'));
      await tester.enterText(find.byType(TextField), '9123456780');
      await tester.pump();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();

      expect(find.text('Verify your current number'), findsOneWidget);
      await _enterCode(tester, '1234');
      expect(find.text('Verify your new number'), findsOneWidget);
      expect(_state.phone, '+91 9876543210');

      await _enterCode(tester, '1234');
      expect(find.text('Your mobile number has been updated.'), findsOneWidget);
      expect(_state.phone, contains('9123456780'));
      await _close(tester);
    });

    testWidgets('a wrong code shows an error and changes nothing', (
      tester,
    ) async {
      await _open(tester);
      _api.phoneOk = true;
      await _tapVisible(tester, find.text('Change Mobile Number'));
      await tester.enterText(find.byType(TextField), '9123456780');
      await tester.pump();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();

      await _enterCode(tester, '0000');
      expect(find.text('Wrong code. Try again.'), findsOneWidget);
      expect(_state.phone, '+91 9876543210');
      await _close(tester);
    });

    testWidgets('rejects invalid and unchanged numbers locally', (
      tester,
    ) async {
      await _open(tester);
      await _tapVisible(tester, find.text('Change Mobile Number'));
      await tester.enterText(find.byType(TextField), '1234567890');
      await tester.pump();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid 10-digit mobile number.'), findsOne);

      await tester.enterText(find.byType(TextField), '9876543210');
      await tester.pump();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      expect(find.text('This is already your number.'), findsOneWidget);
    });

    testWidgets('says so when no backend is connected', (tester) async {
      await _open(tester);
      await _tapVisible(tester, find.text('Change Mobile Number'));
      await tester.enterText(find.byType(TextField), '9123456780');
      await tester.pump();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      expect(find.text(_unavailable), findsOneWidget);
      expect(_state.phone, '+91 9876543210');
    });

    testWidgets('an expired session returns to the start', (tester) async {
      await _open(tester);
      _api.failWith = const AccountApiException(AccountError.sessionExpired);
      await _tapVisible(tester, find.text('Change Mobile Number'));
      await tester.enterText(find.byType(TextField), '9123456780');
      await tester.pump();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      expect(find.text('I Want to Work'), findsOneWidget);
      expect(_state.isSignedIn, isFalse);
    });
  });

  group('delete account', () {
    Future<void> toConfirm(WidgetTester tester) async {
      await _tapVisible(tester, find.text('Delete Account'));
      await tester.ensureVisible(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await _enterCode(tester, '1234');
    }

    testWidgets('never claims success when no backend exists', (tester) async {
      await _open(tester);
      await _tapVisible(tester, find.text('Delete Account'));
      await tester.ensureVisible(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text(_unavailable), findsOneWidget);
      expect(find.textContaining('deleted'), findsNothing);
      expect(_state.isSignedIn, isTrue);
    });

    testWidgets('a received request is not reported as deleted', (
      tester,
    ) async {
      await _open(tester);
      _api.deletion = DeletionStatus.received;
      await toConfirm(tester);
      await _tapVisible(
        tester,
        find.widgetWithText(ActionButton, 'Delete Account'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Your account deletion request has been received.'),
        findsOneWidget,
      );
      expect(find.text('Your account has been deleted.'), findsNothing);
      expect(_state.isSignedIn, isTrue);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(_state.isSignedIn, isFalse);
      expect(find.text('I Want to Work'), findsOneWidget);
    });

    testWidgets('a completed deletion is confirmed only when reported', (
      tester,
    ) async {
      await _open(tester);
      _api.deletion = DeletionStatus.completed;
      await toConfirm(tester);
      await _tapVisible(
        tester,
        find.widgetWithText(ActionButton, 'Delete Account'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your account has been deleted.'), findsOneWidget);
    });

    testWidgets('a failed request keeps the account and shows the error', (
      tester,
    ) async {
      await _open(tester);
      _api.deletion = DeletionStatus.completed;
      await toConfirm(tester);
      _api.failWith = const AccountApiException(AccountError.network);
      await _tapVisible(
        tester,
        find.widgetWithText(ActionButton, 'Delete Account'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No internet connection. Check your network and try again.'),
        findsOneWidget,
      );
      expect(find.text('Your account has been deleted.'), findsNothing);
      expect(_state.isSignedIn, isTrue);
    });
  });

  group('logout', () {
    testWidgets('cancel keeps the session', (tester) async {
      await _open(tester);
      await _tapVisible(tester, find.text('Logout'));
      expect(find.text('Cancel'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(_state.isSignedIn, isTrue);
      expect(_api.signOutCalls, 0);
    });

    testWidgets('clears local data even if the server call fails', (
      tester,
    ) async {
      await _open(tester);
      _state.setAvatarUrl('https://example.test/me.png');
      _api.failWith = const AccountApiException(AccountError.network);
      await _tapVisible(tester, find.text('Logout'));
      await tester.tap(find.text('Logout').last);
      await tester.pumpAndSettle();

      expect(_api.signOutCalls, 1);
      expect(find.text('I Want to Work'), findsOneWidget);
      expect(_state.isSignedIn, isFalse);
      expect(_state.avatarUrl, isNull);
      expect(_state.phone, isEmpty);
      expect(_store.data?['avatarUrl'], isNull);
    });
  });

  group('language', () {
    testWidgets('applies immediately and is saved', (tester) async {
      await _open(tester);
      await _tapVisible(tester, find.text('Change Language'));
      expect(find.text('हिन्दी'), findsOneWidget);
      expect(find.text('ಕನ್ನಡ'), findsOneWidget);
      expect(find.text('தமிழ்'), findsOneWidget);
      expect(find.text('తెలుగు'), findsOneWidget);

      await tester.tap(find.text('हिन्दी'));
      await tester.pumpAndSettle();
      expect(_state.language, AppLanguage.hindi);
      expect(find.text('Change Language'), findsNothing);

      final restored = AppState(store: _store);
      await restored.restore();
      expect(restored.language, AppLanguage.hindi);
    });
  });

  group('consent', () {
    testWidgets('has no contact sharing switch', (tester) async {
      await _open(tester);
      await _tapVisible(tester, find.text('Manage Privacy & Consent'));
      expect(find.byType(Switch), findsNothing);
    });
  });

  group('profile picture', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(find.byType(ProfileAvatar).first);
      await tester.pumpAndSettle();
    }

    testWidgets('a failed upload is reported and nothing is saved', (
      tester,
    ) async {
      await _open(tester);
      await openSheet(tester);
      await tester.tap(find.text('Choose from gallery'));
      await tester.pumpAndSettle();
      expect(find.text(_unavailable), findsOneWidget);
      expect(_state.avatarUrl, isNull);
    });

    testWidgets('a successful upload sets the picture', (tester) async {
      await _open(tester);
      _api.uploadOk = true;
      await openSheet(tester);
      await tester.tap(find.text('Take photo'));
      await tester.pumpAndSettle();
      expect(_state.avatarUrl, 'https://example.test/me.png');
      expect(find.text('Profile picture updated'), findsOneWidget);
    });

    testWidgets('blocked permission offers app settings', (tester) async {
      await _open(tester);
      _picker.error = const PhotoPermissionDenied(PhotoSource.camera);
      await openSheet(tester);
      await tester.tap(find.text('Take photo'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Permission is blocked. Allow it in app settings and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Open settings'), findsOneWidget);
    });

    testWidgets('an invalid file is refused', (tester) async {
      await _open(tester);
      _picker.error = const PhotoInvalid();
      await openSheet(tester);
      await tester.tap(find.text('Choose from gallery'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This picture cannot be used. Choose a JPG or PNG under 2 MB.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('remove keeps the picture when the server refuses', (
      tester,
    ) async {
      await _open(tester);
      _state.setAvatarUrl('https://example.test/me.png');
      await tester.pumpAndSettle();
      await openSheet(tester);
      await tester.tap(find.text('Remove picture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove picture').last);
      await tester.pumpAndSettle();
      expect(_state.avatarUrl, isNotNull);
      expect(find.text(_unavailable), findsOneWidget);

      _api.removeOk = true;
      await openSheet(tester);
      await tester.tap(find.text('Remove picture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove picture').last);
      await tester.pumpAndSettle();
      expect(_state.avatarUrl, isNull);
    });
  });
}
