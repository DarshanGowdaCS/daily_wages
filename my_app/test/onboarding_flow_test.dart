import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/account_api.dart';
import 'package:my_app/app_state.dart';
import 'package:my_app/auth_api.dart';
import 'package:my_app/availability_toggle.dart';
import 'package:my_app/location_gate.dart';
import 'package:my_app/main.dart';
import 'package:my_app/models.dart';
import 'package:my_app/photo_picker.dart';
import 'package:my_app/screens/language_page.dart';
import 'package:my_app/screens/onboarding_pages.dart';
import 'package:my_app/session_store.dart';
import 'package:my_app/sms_code_listener.dart';

import 'login_helpers.dart';

class _Location extends LocationAccess {
  bool on = true;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<DeviceFix> currentFix() async =>
      (latitude: 12.9716, longitude: 77.5946, accuracyMeters: 20.0);

  @override
  Future<String?> placeName(double latitude, double longitude) async => null;

  @override
  Future<bool> isServiceOn() async => on;

  @override
  Future<LocationPermission> permission() async => LocationPermission.always;
}

class _Auth implements AuthApi {
  _Auth({this.role = UserRole.worker, this.name = ''});

  final UserRole role;

  /// Empty for an account that never finished registering.
  String name;
  int verifyCalls = 0;

  @override
  Future<OtpChallenge> requestCode(
    String nationalNumber,
    UserRole role,
  ) async => OtpChallenge(
    id: 'ch1',
    maskedDestination: '+91 ******3210',
    expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    resendAvailableAt: DateTime.now().add(const Duration(seconds: 30)),
  );

  @override
  Future<AuthSession> verifyCode({
    required String challengeId,
    required String code,
    String? name,
    String? language,
  }) async {
    verifyCalls++;
    return AuthSession(
      tokens: AuthTokens(
        accessToken: 'a1',
        refreshToken: 'r1',
        accessExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
      role: role,
      nationalNumber: '9876543210',
      name: this.name,
    );
  }

  @override
  Future<AuthTokens?> refresh(String refreshToken) async => null;
}

class _Account extends UnavailableAccountApi
    implements ProfileNameApi, ProfileLanguageApi {
  final saved = <String>[];
  final languages = <String>[];
  bool failSave = false;
  int uploads = 0;

  @override
  Future<void> saveLanguage(String code) async => languages.add(code);

  @override
  Future<void> saveName(String name) async {
    if (failSave) throw const AccountApiException(AccountError.network);
    saved.add(name);
  }

  @override
  Future<String> uploadProfilePhoto(
    Uint8List bytes, {
    required String mimeType,
  }) async {
    uploads++;
    return 'https://example.test/me.png';
  }
}

class _Sms extends SmsCodeListener {
  final codes = StreamController<String>.broadcast();
  int stops = 0;

  @override
  Stream<String> start() => codes.stream;

  @override
  Future<void> stop() async => stops++;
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

late _Auth _auth;
late _Location _location;
late _Account _account;
late _Picker _picker;
late MemorySessionStore _store;
late MemoryTokenStore _tokenStore;
late AppState _state;

Future<void> _launch(WidgetTester tester) async {
  locationAccess = _location;
  photoPicker = _picker;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  _state = AppState(
    store: _store,
    authApi: _auth,
    tokens: SessionTokens(store: _tokenStore, auth: _auth),
    accountApi: _account,
  );
  await _state.restore();
  await tester.pumpWidget(KaamNowApp(state: _state));
  await tester.pumpAndSettle();
}

Future<void> _fresh(WidgetTester tester, {_Auth? auth}) async {
  _auth = auth ?? _Auth();
  _location = _Location();
  _account = _Account();
  _picker = _Picker();
  _store = MemorySessionStore();
  _tokenStore = MemoryTokenStore();
  await _launch(tester);
}

/// Closes the app and opens it again on the same saved data.
Future<void> _relaunch(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _launch(tester);
}

Future<void> _typeName(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('name_field')), text);
  await tester.pump();
}

bool _continueEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed !=
    null;

void main() {
  group('name rules', () {
    test('trims and collapses spaces', () {
      expect(cleanName('  Ravi   Kumar '), 'Ravi Kumar');
    });

    test('accepts letters in any script', () {
      expect(isValidName('Ravi Kumar'), isTrue);
      expect(isValidName('ರವಿ ಕುಮಾರ್'), isTrue);
      expect(isValidName('रवि कुमार'), isTrue);
      expect(isValidName('ரவி'), isTrue);
      expect(isValidName('రవి'), isTrue);
    });

    test('rejects empty, digits-only, symbols-only and too long', () {
      expect(isValidName(''), isFalse);
      expect(isValidName('    '), isFalse);
      expect(isValidName('12345'), isFalse);
      expect(isValidName('!!!'), isFalse);
      expect(isValidName('a' * 61), isFalse);
      expect(isValidName('a' * 60), isTrue);
    });
  });

  group('first start', () {
    testWidgets('shows the language picker first and applies a choice', (
      tester,
    ) async {
      await _fresh(tester);
      expect(find.text('Choose your language'), findsOneWidget);
      for (final label in ['English', 'ಕನ್ನಡ', 'हिन्दी', 'தமிழ்', 'తెలుగు']) {
        expect(find.text(label), findsOneWidget);
      }

      await tester.tap(find.text('ಕನ್ನಡ'));
      await tester.pumpAndSettle();
      expect(_state.language, AppLanguage.kannada);
      expect(find.text('ನಿಮ್ಮ ಭಾಷೆಯನ್ನು ಆರಿಸಿ'), findsOneWidget);

      await tapContinue(tester);
      expect(find.text('ನನಗೆ ಕೆಲಸ ಬೇಕು'), findsOneWidget);
      expect(find.text('ನನಗೆ ಕೆಲಸಗಾರರು ಬೇಕು'), findsOneWidget);
    });

    testWidgets('role cards lead to the number screen', (tester) async {
      await _fresh(tester);
      await tapContinue(tester);
      expect(find.text('I Want to Work'), findsOneWidget);
      expect(find.text('I Need Workers'), findsOneWidget);
      await tester.tap(find.text('I Want to Work'));
      await tester.pumpAndSettle();
      expect(find.text('Enter Your Mobile Number'), findsOneWidget);
      expect(_state.role, UserRole.worker);
    });
  });

  group('mobile number', () {
    testWidgets('keeps digits only, at most ten, and validates', (
      tester,
    ) async {
      await _fresh(tester);
      await tapContinue(tester);
      await tester.tap(find.text('I Want to Work'));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.byKey(const Key('phone_field')),
      );
      expect(field.keyboardType, TextInputType.phone);
      expect(field.autofocus, isTrue);
      expect(
        find.descendant(
          of: find.byKey(const Key('country_code')),
          matching: find.text('+91'),
        ),
        findsOneWidget,
      );
      expect(_continueEnabled(tester), isFalse);

      await tester.enterText(
        find.byKey(const Key('phone_field')),
        '98a76-5 43210 99',
      );
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('phone_field')))
            .controller!
            .text,
        '9876543210',
      );
      expect(_continueEnabled(tester), isTrue);

      // Not an Indian mobile number: cannot continue.
      await tester.enterText(
        find.byKey(const Key('phone_field')),
        '5876543210',
      );
      await tester.pump();
      expect(_continueEnabled(tester), isFalse);
      expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('phone_field')), '98765');
      await tester.pump();
      expect(_continueEnabled(tester), isFalse);
    });

    testWidgets('the code screen masks the number and goes back to edit', (
      tester,
    ) async {
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', stopAtPhone: true);
      expect(find.byKey(const Key('otp_field')), findsOneWidget);
      expect(find.textContaining('+91 ******3210'), findsOneWidget);
      expect(find.textContaining('9876543210'), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      // The typed number is still there.
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('phone_field')))
            .controller!
            .text,
        '9876543210',
      );
    });
  });

  group('new worker', () {
    testWidgets('name, skipped photo, then the worker home', (tester) async {
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', code: '472581');
      expect(_auth.verifyCalls, 1);
      expect(find.text("What's Your Name?"), findsOneWidget);
      expect(_state.onboarding, OnboardingStep.name);

      await _typeName(tester, '  Ravi   Kumar ');
      await tapContinue(tester);
      expect(_account.saved, ['Ravi Kumar']);
      expect(find.text('Add Your Photo'), findsOneWidget);
      expect(_state.onboarding, OnboardingStep.photo);

      await tester.tap(find.text('Skip for Now'));
      await tester.pumpAndSettle();

      expect(_state.onboarding, isNull);
      expect(_state.avatarUrl, isNull);
      expect(_state.workerName, 'Ravi Kumar');
      // Home keeps only the toggle and skills, with the empty-state hint.
      expect(find.text('Available for Work'), findsOneWidget);
      expect(find.text('My Skills'), findsOneWidget);
      expect(find.text('Add your skills to find work'), findsOneWidget);
      expect(_state.available, isFalse);
      expect(find.text('Add Your Photo'), findsNothing);
      expect(find.text('Welcome'), findsNothing);

      // A relaunch goes straight to the home, not the registration screens.
      await _relaunch(tester);
      expect(find.text('Available for Work'), findsOneWidget);
      expect(find.text("What's Your Name?"), findsNothing);
    });

    testWidgets('a photo can be taken, previewed and saved', (tester) async {
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', code: '472581');
      await _typeName(tester, 'Ravi');
      await tapContinue(tester);

      await tester.tap(find.text('Take Photo'));
      await tester.pumpAndSettle();
      expect(find.text('Preview'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(_account.uploads, 1);
      expect(_state.avatarUrl, 'https://example.test/me.png');
      // Skip is replaced by Continue once there is a picture.
      expect(find.text('Skip for Now'), findsNothing);
      await tapContinue(tester);
      expect(find.text('Available for Work'), findsOneWidget);
      expect(_state.onboarding, isNull);
    });

    testWidgets('a blocked camera still lets the user skip', (tester) async {
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', code: '472581');
      await _typeName(tester, 'Ravi');
      await tapContinue(tester);

      _picker.error = const PhotoPermissionDenied(PhotoSource.camera);
      await tester.tap(find.text('Take Photo'));
      // The page shows a spinner while the dialog is open, so it never settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Open settings'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Skip for Now'));
      await tester.pumpAndSettle();
      expect(find.text('Available for Work'), findsOneWidget);
    });

    testWidgets('an invalid name cannot continue', (tester) async {
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', code: '472581');
      expect(_continueEnabled(tester), isFalse);
      await _typeName(tester, '12345');
      expect(_continueEnabled(tester), isFalse);
      await _typeName(tester, '   ');
      expect(_continueEnabled(tester), isFalse);
      await _typeName(tester, 'a' * 61);
      expect(_continueEnabled(tester), isFalse);
      expect(
        find.text('Enter a name using letters (up to 60).'),
        findsOneWidget,
      );
      await _typeName(tester, 'ರವಿ ಕುಮಾರ್');
      expect(_continueEnabled(tester), isTrue);
    });

    testWidgets('a failed save keeps the typed name and can be retried', (
      tester,
    ) async {
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', code: '472581');
      _account.failSave = true;
      await _typeName(tester, 'Ravi Kumar');
      await tapContinue(tester);

      expect(find.byKey(const Key('name_field')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('name_field')))
            .controller!
            .text,
        'Ravi Kumar',
      );
      expect(_state.onboarding, OnboardingStep.name);
      expect(_account.saved, isEmpty);

      _account.failSave = false;
      await tapContinue(tester);
      expect(_account.saved, ['Ravi Kumar']);
      expect(find.text('Add Your Photo'), findsOneWidget);
    });

    testWidgets('an interrupted registration resumes at the last step', (
      tester,
    ) async {
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', code: '472581');
      // Closed on the name screen: it is shown again.
      await _relaunch(tester);
      expect(find.text("What's Your Name?"), findsOneWidget);
      expect(_state.isSignedIn, isTrue);

      await _typeName(tester, 'Ravi');
      await tapContinue(tester);
      // Closed on the photo screen: resumes there, name not asked again.
      await _relaunch(tester);
      expect(find.text('Add Your Photo'), findsOneWidget);
      expect(find.text("What's Your Name?"), findsNothing);
    });
  });

  group('returning users', () {
    testWidgets('an existing worker signs in and goes straight home', (
      tester,
    ) async {
      await _fresh(tester, auth: _Auth(name: 'Ravi'));
      await loginFlow(tester, 'I Want to Work', code: '472581');
      expect(_state.onboarding, isNull);
      expect(find.text("What's Your Name?"), findsNothing);
      expect(find.text('Add Your Photo'), findsNothing);
      expect(find.text('Available for Work'), findsOneWidget);
      expect(_state.workerName, 'Ravi');
    });

    testWidgets('a signed-out returning user is asked for the language', (
      tester,
    ) async {
      await _fresh(tester, auth: _Auth(name: 'Ravi'));
      await loginFlow(tester, 'I Want to Work', code: '472581');
      _state.signOut();
      await _relaunch(tester);
      expect(find.byType(LanguagePage), findsOneWidget);
      await tapContinue(tester);
      expect(find.text('I Want to Work'), findsOneWidget);
    });
  });

  group('business', () {
    testWidgets('shares the flow and asks for the business name', (
      tester,
    ) async {
      await _fresh(tester, auth: _Auth(role: UserRole.business));
      await loginFlow(tester, 'I Need Workers', code: '472581');
      expect(find.text("What's Your Business Name?"), findsOneWidget);

      await _typeName(tester, 'Sri Constructions');
      await tapContinue(tester);
      expect(_account.saved, ['Sri Constructions']);
      expect(_state.businessName, 'Sri Constructions');

      await tester.tap(find.text('Skip for Now'));
      await tester.pumpAndSettle();
      expect(find.text('What work do you need?'), findsOneWidget);
      expect(_state.onboarding, isNull);

      // Later edits reach the server too.
      _state.setBusinessName('Sri Builders');
      await tester.pump();
      expect(_account.saved.last, 'Sri Builders');
    });
  });

  group('server sync', () {
    testWidgets('the chosen language is saved once signed in', (tester) async {
      await _fresh(tester);
      await loginFlow(
        tester,
        'ನನಗೆ ಕೆಲಸ ಬೇಕು',
        language: 'ಕನ್ನಡ',
        code: '472581',
      );
      expect(_account.languages, contains('kn'));
      _state.setLanguage(AppLanguage.marathi);
      await tester.pump();
      // Marathi is not stored by the server yet, so nothing is sent.
      expect(_account.languages.last, 'kn');
    });
  });

  group('sms autofill', () {
    testWidgets('a code from the SMS fills the boxes and verifies once', (
      tester,
    ) async {
      final sms = _Sms();
      smsCodeListener = sms;
      addTearDown(() => smsCodeListener = const AndroidSmsCodeListener());
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', stopAtPhone: true);

      // A code of the wrong length is ignored.
      sms.codes.add('1234');
      await tester.pumpAndSettle();
      expect(_auth.verifyCalls, 0);

      sms.codes.add('472581');
      sms.codes.add('472581');
      await tester.pumpAndSettle();
      expect(_auth.verifyCalls, 1);
      expect(find.text("What's Your Name?"), findsOneWidget);
      expect(sms.stops, greaterThan(0));
    });
  });

  group('worker location', () {
    testWidgets('is not asked at the phone step', (tester) async {
      await _fresh(tester);
      _location.on = false;
      await loginFlow(tester, 'I Want to Work', stopAtPhone: true);
      expect(find.text('📍 Turn on location'), findsNothing);
      expect(find.byKey(const Key('otp_field')), findsOneWidget);
    });

    testWidgets('a refusal on Home shows a banner that can retry', (
      tester,
    ) async {
      await _fresh(tester);
      _location.on = false;
      await loginFlow(tester, 'I Want to Work', code: '472581');
      await _typeName(tester, 'Ravi');
      await tapContinue(tester);
      await tester.tap(find.text('Skip for Now'));
      await tester.pumpAndSettle();

      // Home asks; the worker cancels and the rest of Home still works.
      expect(find.text('📍 Turn on location'), findsOneWidget);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
      expect(
        find.text('Turn on location so businesses near you can find you.'),
        findsOneWidget,
      );
      expect(find.text('Available for Work'), findsOneWidget);

      _location.on = true;
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(
        find.text('Turn on location so businesses near you can find you.'),
        findsNothing,
      );
    });
  });

  group('worker home', () {
    testWidgets('cannot go available before adding a skill', (tester) async {
      await _fresh(tester);
      await loginFlow(tester, 'I Want to Work', code: '472581');
      await _typeName(tester, 'Ravi');
      await tapContinue(tester);
      await tester.tap(find.text('Skip for Now'));
      await tester.pumpAndSettle();

      expect(_state.available, isFalse);
      await tester.tap(find.byType(AvailabilityToggle));
      await tester.pumpAndSettle();
      expect(_state.available, isFalse);
      expect(find.text('Add a skill before you go available.'), findsOneWidget);
    });
  });
}
