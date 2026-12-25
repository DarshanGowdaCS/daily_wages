import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/account_api.dart';
import 'package:my_app/app_state.dart';
import 'package:my_app/auth_api.dart';
import 'package:my_app/location_gate.dart';
import 'package:my_app/main.dart';
import 'package:my_app/models.dart';
import 'package:my_app/session_store.dart';
import 'package:my_app/worker_api.dart';

import 'login_helpers.dart';

class _Location extends LocationAccess {
  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<DeviceFix> currentFix() async =>
      (latitude: 12.9716, longitude: 77.5946, accuracyMeters: 20.0);

  @override
  Future<String?> placeName(double latitude, double longitude) async => null;

  @override
  Future<bool> isServiceOn() async => true;

  @override
  Future<LocationPermission> permission() async => LocationPermission.always;
}

AuthTokens _tokens(String access, {Duration life = const Duration(hours: 1)}) =>
    AuthTokens(
      accessToken: access,
      refreshToken: 'r-$access',
      accessExpiresAt: DateTime.now().add(life),
    );

class _FakeAuth implements AuthApi {
  final requested = <String>[];
  final verified = <String>[];
  String? language;
  // An existing worker has a name; a new one does not.
  String userName = 'Ravi';
  String? photoUrl;
  Object? verifyError;
  AuthTokens? refreshTo;
  var refreshCalls = 0;

  @override
  Future<OtpChallenge> requestCode(String nationalNumber, UserRole role) async {
    requested.add('$nationalNumber:${role.name}');
    return OtpChallenge(
      id: 'ch1',
      maskedDestination: '+91 ******3210',
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      resendAvailableAt: DateTime.now().add(const Duration(seconds: 30)),
    );
  }

  @override
  Future<AuthSession> verifyCode({
    required String challengeId,
    required String code,
    String? name,
    String? language,
  }) async {
    verified.add(code);
    this.language = language;
    final error = verifyError;
    if (error != null) throw error;
    return AuthSession(
      tokens: _tokens('a1'),
      role: UserRole.worker,
      nationalNumber: '9876543210',
      name: userName,
      photoUrl: photoUrl,
    );
  }

  @override
  Future<AuthTokens?> refresh(String refreshToken) async {
    refreshCalls++;
    return refreshTo;
  }
}

class _FakeWorker implements WorkerApi, WorkerProfileApi {
  final published = <(double, double)>[];
  final pushed = <String>[];

  @override
  Future<void> updateAvailability({required bool available}) async {}

  @override
  Future<void> updateSkills(Set<Skill> skills) async {}

  @override
  Future<WorkerServerProfile> fetchProfile() async => const WorkerServerProfile(
    name: 'Ravi',
    skills: {Skill.plumber},
    available: true,
    allowContact: true,
  );

  @override
  Future<void> updateProfile({
    String? name,
    bool? allowContact,
    double? latitude,
    double? longitude,
  }) async {
    if (latitude != null && longitude != null) {
      published.add((latitude, longitude));
    }
    if (name != null) pushed.add('name:$name');
    if (allowContact != null) pushed.add('contact:$allowContact');
  }
}

void main() {
  group('server login', () {
    late _FakeAuth auth;
    late _FakeWorker worker;
    late MemoryTokenStore tokenStore;
    late AppState state;

    Future<void> start(WidgetTester tester, {String? photoUrl}) async {
      locationAccess = _Location();
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      auth = _FakeAuth()..photoUrl = photoUrl;
      worker = _FakeWorker();
      tokenStore = MemoryTokenStore();
      state = AppState(
        store: MemorySessionStore(),
        authApi: auth,
        tokens: SessionTokens(store: tokenStore, auth: auth),
        workerApi: worker,
      );
      await state.restore();
      await tester.pumpWidget(KaamNowApp(state: state));
      await tester.pumpAndSettle();
      await tapContinue(tester);
      await tester.tap(find.text('I Want to Work'));
      await tester.pumpAndSettle();
      await submitPhone(tester);
    }

    testWidgets('asks the server for a 6-digit code and signs in', (
      tester,
    ) async {
      await start(tester);
      expect(auth.requested, ['9876543210:worker']);

      // Four digits are not enough when the server sends six.
      await submitCode(tester, '4725');
      expect(auth.verified, isEmpty);

      // The sixth digit submits by itself; there is nothing to press.
      await submitCode(tester, '472581');

      expect(auth.verified, ['472581']);
      expect(state.phone, '+91 9876543210');
      expect(state.role, UserRole.worker);
      expect(await state.tokens!.hasSession, isTrue);
      expect(tokenStore.tokens?.accessToken, 'a1');
      // The profile comes from the server, not the demo defaults.
      expect(state.workerName, 'Ravi');
      expect(state.skills, {Skill.plumber});
      expect(state.available, isTrue);
      expect(state.allowContactSharing, isTrue);
      expect(worker.published, [(12.9716, 77.5946)]);
      // An existing worker goes straight to the worker home.
      expect(state.onboarding, isNull);
      expect(find.text('Available for Work'), findsOneWidget);
      expect(find.text("What's Your Name?"), findsNothing);
    });

    testWidgets('a picture saved on another device is restored', (
      tester,
    ) async {
      await start(tester, photoUrl: 'https://example.test/photos/abc');
      state.setAvatarUrl('https://example.test/stale.png');
      await submitCode(tester, '472581');
      expect(state.avatarUrl, 'https://example.test/photos/abc');
    });

    testWidgets('a wrong code shows an error and does not sign in', (
      tester,
    ) async {
      await start(tester);
      auth.verifyError = const AccountApiException(AccountError.invalidOtp);
      await submitCode(tester, '111111');

      // Submitted once, not repeatedly.
      expect(auth.verified, ['111111']);
      expect(state.isSignedIn, isFalse);
      expect(await state.tokens!.hasSession, isFalse);
      expect(find.byKey(const Key('otp_field')), findsOneWidget);
    });

    testWidgets('name and contact choice are sent to the server', (
      tester,
    ) async {
      await start(tester);
      await submitCode(tester, '472581');

      state.setWorkerName('Ravi K');
      state.setAllowContactSharing(false);
      await tester.pump();
      expect(worker.pushed, ['name:Ravi K', 'contact:false']);
    });

    testWidgets('sign-out forgets the tokens', (tester) async {
      await start(tester);
      await submitCode(tester, '472581');

      state.signOut();
      await tester.pump();
      expect(await state.tokens!.hasSession, isFalse);
      expect(state.isSignedIn, isFalse);
    });
  });

  test('a saved profile without tokens is not a session', () async {
    final store = MemorySessionStore();
    final auth = _FakeAuth();
    final first = AppState(
      store: store,
      authApi: auth,
      tokens: SessionTokens(store: MemoryTokenStore(), auth: auth),
    );
    first.role = UserRole.worker;
    first.signIn('+91 9876543210');
    await first.restore();

    final second = AppState(
      store: store,
      authApi: auth,
      tokens: SessionTokens(store: MemoryTokenStore(), auth: auth),
    );
    await second.restore();
    expect(second.isSignedIn, isFalse);
  });

  group('SessionTokens', () {
    test(
      'renews an expiring access token once for concurrent callers',
      () async {
        final auth = _FakeAuth()..refreshTo = _tokens('a2');
        final store = MemoryTokenStore()
          ..tokens = _tokens('a1', life: const Duration(seconds: 5));
        final tokens = SessionTokens(store: store, auth: auth);

        final results = await Future.wait([
          tokens.bearerToken(),
          tokens.bearerToken(),
        ]);
        expect(results, ['a2', 'a2']);
        expect(auth.refreshCalls, 1);
        expect(store.tokens?.accessToken, 'a2');
      },
    );

    test('a rejected refresh token ends the session', () async {
      final auth = _FakeAuth();
      final store = MemoryTokenStore()
        ..tokens = _tokens('a1', life: const Duration(seconds: 5));
      final tokens = SessionTokens(store: store, auth: auth);

      expect(await tokens.bearerToken(), isNull);
      expect(await tokens.hasSession, isFalse);
      expect(store.tokens, isNull);
    });

    test('a fresh token is sent without refreshing', () async {
      final auth = _FakeAuth();
      final store = MemoryTokenStore()..tokens = _tokens('a1');
      final tokens = SessionTokens(store: store, auth: auth);
      expect(await tokens.bearerToken(), 'a1');
      expect(auth.refreshCalls, 0);
    });
  });
}
