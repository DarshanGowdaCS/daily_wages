import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/account_api.dart';
import 'package:my_app/account_ui.dart';
import 'package:my_app/app_state.dart';
import 'package:my_app/main.dart';
import 'package:my_app/models.dart';
import 'package:my_app/photo_picker.dart';
import 'package:my_app/profile_widgets.dart';
import 'package:my_app/session_store.dart';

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

late _Api _api;
late _Picker _picker;
late MemorySessionStore _store;
late AppState _state;

Future<void> _open(WidgetTester tester) async {
  _api = _Api();
  _picker = _Picker();
  photoPicker = _picker;
  _store = MemorySessionStore();
  _state = AppState(store: _store, accountApi: _api)
    ..signIn('+91 9876543210')
    ..setRole(UserRole.worker)
    ..setLanguage(AppLanguage.english);
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(KaamNowApp(state: _state));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.account_circle));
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
      expect(find.text('I WANT WORK'), findsOneWidget);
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
      expect(find.text('I WANT WORK'), findsOneWidget);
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
      expect(find.text('I WANT WORK'), findsOneWidget);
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
    testWidgets('only turns on after the server confirms', (tester) async {
      await _open(tester);
      await _tapVisible(tester, find.text('Manage Privacy & Consent'));
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(_state.allowContactSharing, isFalse);
      expect(find.text(_unavailable), findsOneWidget);

      _api.consentOk = true;
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(_state.allowContactSharing, isTrue);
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
      expect(find.text('Preview'), findsOneWidget);

      await tester.tap(find.text('Save'));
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
      await tester.tap(find.text('Save'));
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
