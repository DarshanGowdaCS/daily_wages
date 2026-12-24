import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/app_state.dart';
import 'package:my_app/contact_access.dart';
import 'package:my_app/location_gate.dart';
import 'package:my_app/main.dart';
import 'package:my_app/models.dart';
import 'package:my_app/profile_widgets.dart';
import 'package:my_app/screens/account/edit_profile_screen.dart';
import 'package:my_app/screens/account/help_support_screen.dart';
import 'package:my_app/subscription_api.dart';

class _Location extends LocationAccess {
  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<DeviceFix> currentFix() async =>
      (latitude: 28.613939, longitude: 77.209021, accuracyMeters: 20.0);

  @override
  Future<String?> placeName(double latitude, double longitude) async => null;

  bool serviceOn = true;
  LocationPermission perm = LocationPermission.whileInUse;
  int appSettingsOpened = 0;

  @override
  Future<bool> isServiceOn() async => serviceOn;

  @override
  Future<LocationPermission> permission() async => perm;

  @override
  Future<void> openLocationSettings() async {}

  @override
  Future<void> openAppSettings() async => appSettingsOpened++;
}

late _Location _location;
const _languageTitle = '🌐 Choose Language / भाषा चुनें';
late AppState _state;
DateTime _now = DateTime(2026, 1, 1, 10);

Future<void> _openApp(WidgetTester tester) async {
  _location = _Location();
  _now = DateTime(2026, 1, 1, 10);
  _state = AppState(clock: () => _now);
  locationAccess = _location;
  phoneDialer = _NoDialer();
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(KaamNowApp(state: _state));
}

Future<void> _grant() async {
  (_state.subscriptionApi as DemoSubscriptionApi).grant(
    DemoSubscriptionApi.demoPlans.first,
  );
  await _state.refreshSubscription();
}

class _NoDialer extends PhoneDialer {
  @override
  Future<bool> dial(String number) async => true;
}

Future<void> _login(
  WidgetTester tester,
  String roleLabel, {
  bool pickLanguage = true,
}) async {
  await tester.tap(find.text(roleLabel));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).first, '9876543210');
  await tester.pump();
  await tester.pump();
  await tester.tap(find.text('📩 SEND OTP'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('otp_field')), '4725');
  await tester.pumpAndSettle();
  await tester.tap(find.text('✔ CONTINUE'));
  await tester.pumpAndSettle();
  if (pickLanguage) await _pickEnglish(tester);
}

Future<void> _pickEnglish(WidgetTester tester) async {
  await tester.tap(find.text('English'));
  await tester.pumpAndSettle();
}

Future<void> _loginWorker(WidgetTester tester) => _login(tester, 'I WANT WORK');

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  // Long lists build lazily, so bring the item into the tree first.
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _fillDialog(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).last, text);
  await tester.pump();
  await tester.tap(find.text('SAVE'));
  await tester.pumpAndSettle();
}

Future<void> _openTab(WidgetTester tester, IconData icon) async {
  await tester.tap(find.byIcon(icon).last);
  await tester.pumpAndSettle();
}

void main() {
  group('location permission', () {
    testWidgets('denied permission asks again and can be cancelled', (
      tester,
    ) async {
      await _openApp(tester);
      _location.perm = LocationPermission.denied;
      await _login(tester, 'I WANT WORK', pickLanguage: false);
      expect(find.text('📍 Allow location access'), findsOneWidget);
      expect(find.text('APP SETTINGS'), findsNothing);

      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
      expect(find.text(_languageTitle), findsNothing);

      await tester.tap(find.text('✔ CONTINUE'));
      await tester.pumpAndSettle();
      _location.perm = LocationPermission.whileInUse;
      await tester.tap(find.text('ALLOW'));
      await tester.pumpAndSettle();
      expect(find.text(_languageTitle), findsOneWidget);
    });

    testWidgets('blocked permission points to app settings', (tester) async {
      await _openApp(tester);
      _location.perm = LocationPermission.deniedForever;
      await _login(tester, 'I WANT WORK', pickLanguage: false);
      expect(find.text('📍 Allow location access'), findsOneWidget);

      await tester.tap(find.text('APP SETTINGS'));
      await tester.pump();
      expect(_location.appSettingsOpened, 1);

      _location.perm = LocationPermission.always;
      await tester.tap(find.text("I'VE DONE IT"));
      await tester.pumpAndSettle();
      await _pickEnglish(tester);
      expect(find.text('Available for Work'), findsOneWidget);
    });

    testWidgets('business login does not ask for location', (tester) async {
      await _openApp(tester);
      _location.serviceOn = false;
      _location.perm = LocationPermission.denied;
      await _login(tester, 'I NEED WORKERS', pickLanguage: false);
      expect(find.text('📍 Turn on location'), findsNothing);
      expect(find.text('📍 Allow location access'), findsNothing);
      expect(find.text(_languageTitle), findsOneWidget);

      await _pickEnglish(tester);
      expect(find.text('What work do you need?'), findsOneWidget);
    });
  });

  group('worker', () {
    testWidgets('profile fields can be edited', (tester) async {
      await _openApp(tester);
      await _loginWorker(tester);
      await _openTab(tester, Icons.account_circle);
      await _tapVisible(tester, find.text('Edit Profile').first);

      await _tapVisible(tester, find.text('Name'));
      await _fillDialog(tester, 'Anil Kumar');
      expect(_state.workerName, 'Anil Kumar');

      await _tapVisible(tester, find.text('Experience'));
      await _fillDialog(tester, '8');
      expect(_state.experienceYears, 8);
      expect(find.text('8 years'), findsOneWidget);

      await _tapVisible(tester, find.text('Daily wage'));
      await _fillDialog(tester, '950');
      expect(_state.dailyRate, 950);
      expect(find.text('₹950'), findsOneWidget);

      await _tapVisible(tester, find.text('My area'));
      await _fillDialog(tester, 'Gandhi Nagar');
      expect(_state.workerArea, 'Gandhi Nagar');

      await _tapVisible(tester, find.text('Work distance'));
      await tester.drag(find.byType(Slider), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(_state.workRadiusKm, lessThan(10));
    });

    testWidgets('invalid wage and empty name changes are handled', (
      tester,
    ) async {
      await _openApp(tester);
      await _loginWorker(tester);
      await _openTab(tester, Icons.account_circle);
      await _tapVisible(tester, find.text('Edit Profile').first);

      await _tapVisible(tester, find.text('Daily wage'));
      await _fillDialog(tester, 'abc');
      expect(_state.dailyRate, 800);

      await _tapVisible(tester, find.text('Daily wage'));
      await _fillDialog(tester, '0');
      expect(_state.dailyRate, 800);

      await _tapVisible(tester, find.text('Name'));
      await _fillDialog(tester, '   ');
      expect(_state.workerName, 'Ramesh Kumar');
    });

    testWidgets('home plus button opens the skill selection', (tester) async {
      await _openApp(tester);
      await _loginWorker(tester);

      await _tapVisible(tester, find.byIcon(Icons.add));
      expect(find.text('Save Skills'), findsOneWidget);
    });

    testWidgets('language can be switched from the profile', (tester) async {
      await _openApp(tester);
      await _loginWorker(tester);
      await _openTab(tester, Icons.account_circle);

      await _tapVisible(tester, find.text('Change Language'));
      await tester.tap(find.text('हिन्दी'));
      await tester.pumpAndSettle();
      expect(_state.language, AppLanguage.hindi);
      expect(find.text('भाषा बदलें'), findsOneWidget);

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(_state.language, AppLanguage.english);
      expect(find.text('Change Language'), findsOneWidget);
    });

    testWidgets('worker can log out and log back in', (tester) async {
      await _openApp(tester);
      await _loginWorker(tester);
      await _openTab(tester, Icons.account_circle);
      await _tapVisible(tester, find.text('Logout'));
      expect(find.text('Log out?'), findsOneWidget);
      await tester.tap(find.text('Logout').last);
      await tester.pumpAndSettle();
      expect(find.text('I WANT WORK'), findsOneWidget);
      expect(_state.phone, isEmpty);
    });
  });

  group('business', () {
    testWidgets('name can be edited from the profile header', (tester) async {
      await _openApp(tester);
      await _login(tester, 'I NEED WORKERS');

      await _openTab(tester, Icons.business);
      await tester.tap(
        find.descendant(
          of: find.byType(ProfileHeader),
          matching: find.text('Edit Profile'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(EditProfileScreen), findsOneWidget);
      await _tapVisible(tester, find.text('Name'));
      await _fillDialog(tester, 'Verma Traders');
      expect(_state.businessName, 'Verma Traders');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Verma Traders'), findsOneWidget);
    });

    testWidgets('help opens the support screen', (tester) async {
      await _openApp(tester);
      await _login(tester, 'I NEED WORKERS');
      await _openTab(tester, Icons.business);
      await _tapVisible(tester, find.text('Help & Support'));
      expect(find.byType(HelpSupportScreen), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('expired subscription locks numbers until renewed', (
      tester,
    ) async {
      await _openApp(tester);
      await _login(tester, 'I NEED WORKERS');

      await _grant();
      await tester.pumpAndSettle();

      // Time passes beyond the 30-day plan.
      _now = _now.add(const Duration(days: 31));
      await _state.refreshSubscription();
      await tester.pumpAndSettle();

      await _openTab(tester, Icons.workspace_premium);
      expect(find.text('Subscription expired'), findsOneWidget);
      expect(
        find.text('Worker phone numbers are locked. Renew to continue.'),
        findsOneWidget,
      );

      await _openTab(tester, Icons.business);
      await _tapVisible(tester, find.text('Renew'));
      expect(find.text('Choose Your Plan'), findsWidgets);
      expect(find.text('Subscribe'), findsNothing);
      await _tapVisible(tester, find.text('Renew').first);
      expect(_state.subscription.isActive, isTrue);
      await tester.scrollUntilVisible(
        find.text('Subscription active'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Subscription active'), findsOneWidget);
    });

    testWidgets('active subscription offers Extend and keeps the end date', (
      tester,
    ) async {
      await _openApp(tester);
      await _login(tester, 'I NEED WORKERS');
      await _grant();
      await tester.pumpAndSettle();

      await _openTab(tester, Icons.workspace_premium);
      expect(find.text('Subscription active'), findsOneWidget);
      expect(find.textContaining('Valid until'), findsOneWidget);
      await _tapVisible(tester, find.text('Extend').first);
      expect(_state.subscription.expiresAt, _now.add(const Duration(days: 60)));
    });

    testWidgets('plans come from the server and one is recommended', (
      tester,
    ) async {
      await _openApp(tester);
      await _login(tester, 'I NEED WORKERS');
      await _openTab(tester, Icons.workspace_premium);

      expect(find.text('Choose Your Plan'), findsWidgets);
      expect(find.text('No active subscription'), findsNothing);
      for (final name in ['Monthly', 'Quarterly', 'Yearly']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.text('Recommended'), findsOneWidget);
      expect(find.text('Subscribe'), findsNWidgets(3));
    });
  });
}
