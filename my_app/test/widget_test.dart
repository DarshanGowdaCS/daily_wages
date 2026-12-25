import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/contact_access.dart';
import 'package:my_app/location_gate.dart';
import 'package:my_app/main.dart';

import 'login_helpers.dart';

class _FakeLocation extends LocationAccess {
  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<DeviceFix> currentFix() async =>
      (latitude: 28.613939, longitude: 77.209021, accuracyMeters: 20.0);

  @override
  Future<String?> placeName(double latitude, double longitude) async => null;

  bool serviceOn = true;

  @override
  Future<bool> isServiceOn() async => serviceOn;

  @override
  Future<LocationPermission> permission() async =>
      LocationPermission.whileInUse;

  @override
  Future<void> openLocationSettings() async {}

  @override
  Future<void> openAppSettings() async {}
}

class _FakeDialer extends PhoneDialer {
  final dialed = <String>[];

  @override
  Future<bool> dial(String number) async {
    dialed.add(number);
    return true;
  }
}

late _FakeLocation _location;
late _FakeDialer _dialer;

Future<void> _openApp(WidgetTester tester) async {
  _location = _FakeLocation();
  _dialer = _FakeDialer();
  locationAccess = _location;
  phoneDialer = _dialer;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const KaamNowApp());
}

Future<void> _login(WidgetTester tester, String roleLabel) =>
    loginFlow(tester, roleLabel);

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

void main() {
  testWidgets('Language, role and OTP login lead straight to home', (
    tester,
  ) async {
    await _openApp(tester);
    expect(find.text('Choose your language'), findsOneWidget);
    expect(find.text('हिन्दी'), findsOneWidget);

    await _login(tester, 'I Want to Work');
    // No second language prompt after sign-in.
    expect(find.text('Choose your language'), findsNothing);
    expect(find.text('Available for Work'), findsOneWidget);
    expect(find.text('My Skills'), findsOneWidget);
  });

  testWidgets('Worker navigation has no job screens and shows profile tabs', (
    tester,
  ) async {
    await _openApp(tester);
    await _login(tester, 'I Want to Work');

    expect(find.text('Available for Work'), findsOneWidget);
    for (final label in ['Home', 'Profile']) {
      expect(find.text(label), findsWidgets);
    }
    expect(find.byIcon(Icons.construction), findsNothing);
    expect(find.byIcon(Icons.event_available), findsNothing);
    expect(find.text('Jobs'), findsNothing);
    expect(find.text('My Jobs'), findsNothing);
    expect(find.textContaining('APPLY'), findsNothing);

    await tester.tap(find.byIcon(Icons.account_circle));
    await tester.pumpAndSettle();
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
      expect(find.text(label), findsWidgets);
    }
  });

  testWidgets('Contact sharing stays off when the server cannot record it', (
    tester,
  ) async {
    await _openApp(tester);
    await _login(tester, 'I Want to Work');

    await tester.tap(find.byIcon(Icons.account_circle));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Manage Privacy & Consent'));
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(
      find.text('This service is not available yet. Please try again later.'),
      findsOneWidget,
    );
  });

  testWidgets('Business profile shows subscription state and renew flow', (
    tester,
  ) async {
    await _openApp(tester);
    await _login(tester, 'I Need Workers');
    await tester.tap(find.byIcon(Icons.business));
    await tester.pumpAndSettle();

    expect(find.text('No active subscription'), findsOneWidget);
    await _tapVisible(tester, find.text('Choose Your Plan'));
    expect(find.text('Subscribe'), findsNWidgets(3));

    await _tapVisible(tester, find.text('Subscribe').first);
    await tester.scrollUntilVisible(
      find.text('Subscription active'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Subscription active'), findsOneWidget);
    expect(find.textContaining('Valid until'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.business));
    await tester.pumpAndSettle();
    expect(find.text('Subscription active'), findsOneWidget);
    expect(find.text('Logout'), findsOneWidget);
    expect(find.text('Delete Account'), findsOneWidget);
  });

  testWidgets('Login asks the user to switch location on', (tester) async {
    await _openApp(tester);
    _location.serviceOn = false;
    await loginFlow(tester, 'I Want to Work', stopAtPhone: true);
    expect(find.text('📍 Turn on location'), findsOneWidget);
    expect(find.byKey(const Key('otp_field')), findsNothing);

    _location.serviceOn = true;
    await tester.tap(find.text("I'VE DONE IT"));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('otp_field')), findsOneWidget);
  });

  testWidgets('Business can log out from the profile', (tester) async {
    await _openApp(tester);
    await _login(tester, 'I Need Workers');
    await tester.tap(find.byIcon(Icons.business));
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.text('Logout'));
    await tester.tap(find.text('Logout').last);
    await tester.pumpAndSettle();
    expect(find.text('I Need Workers'), findsOneWidget);
  });
}
