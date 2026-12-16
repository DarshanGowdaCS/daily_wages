import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/location_gate.dart';
import 'package:my_app/main.dart';

class _FakeLocation extends LocationAccess {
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

late _FakeLocation _location;

Future<void> _openApp(WidgetTester tester) async {
  _location = _FakeLocation();
  locationAccess = _location;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const KaamNowApp());
}

Future<void> _login(WidgetTester tester, String roleLabel) async {
  await tester.tap(find.text('NEXT ➜'));
  await tester.pumpAndSettle();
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
}

void main() {
  testWidgets('Language, role and OTP login lead to worker skills', (
    tester,
  ) async {
    await _openApp(tester);
    expect(find.text('हिन्दी'), findsOneWidget);

    await _login(tester, 'I WANT WORK');
    expect(find.text('What work do you do?'), findsOneWidget);
    expect(find.text('NEXT ➜'), findsOneWidget);

    await tester.tap(find.text('NEXT ➜'));
    await tester.pumpAndSettle();
    expect(find.text('🙏 Namaste, Ramesh'), findsOneWidget);
    expect(find.text('3 new jobs near you'), findsOneWidget);
  });

  testWidgets('Worker can apply to a job and see it in My Jobs', (
    tester,
  ) async {
    await _openApp(tester);
    await _login(tester, 'I WANT WORK');
    await tester.tap(find.text('NEXT ➜'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.work));
    await tester.pumpAndSettle();
    await tester.tap(find.text('✔ APPLY').first);
    await tester.pumpAndSettle();
    expect(find.text('✔ Applied. The owner will contact you'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.assignment));
    await tester.pumpAndSettle();
    expect(find.text('📍 I REACHED (Check-in)'), findsOneWidget);
  });

  testWidgets('Business can post a job through the 4 steps', (tester) async {
    await _openApp(tester);
    await _login(tester, 'I NEED WORKERS');
    expect(find.text('🏢 Sharma Builders'), findsOneWidget);

    await tester.tap(find.text('➕ POST NEW JOB'));
    await tester.pumpAndSettle();
    expect(find.text('➕ Post Job – Step 1/4'), findsOneWidget);

    await tester.tap(find.text('Carpenter'));
    await tester.pump();
    await tester.tap(find.text('NEXT ➜'));
    await tester.pumpAndSettle();
    expect(find.text('➕ Post Job – Step 2/4'), findsOneWidget);

    await tester.tap(find.text('NEXT ➜'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEXT ➜'));
    await tester.pumpAndSettle();
    expect(find.text('➕ Post Job – Step 4/4'), findsOneWidget);

    await tester.tap(find.text('✔ POST JOB'));
    await tester.pumpAndSettle();
    expect(find.text('🔨 Carpenter ×1'), findsOneWidget);
  });

  testWidgets('Business can hire an applicant', (tester) async {
    await _openApp(tester);
    await _login(tester, 'I NEED WORKERS');

    await tester.tap(find.text('🧱 Mason ×3'));
    await tester.pumpAndSettle();
    expect(find.text('Hired: 2 of 3'), findsOneWidget);

    await tester.tap(find.text('✔ HIRE').first);
    await tester.pumpAndSettle();
    expect(find.text('Hired: 3 of 3'), findsOneWidget);
  });

  testWidgets('Login asks the user to switch location on', (tester) async {
    await _openApp(tester);
    _location.serviceOn = false;
    await _login(tester, 'I WANT WORK');
    expect(find.text('📍 Turn on location'), findsOneWidget);
    expect(find.text('What work do you do?'), findsNothing);

    _location.serviceOn = true;
    await tester.tap(find.text("I'VE DONE IT"));
    await tester.pumpAndSettle();
    expect(find.text('What work do you do?'), findsOneWidget);
  });

  testWidgets('Account deletion needs consent, then can be cancelled', (
    tester,
  ) async {
    await _openApp(tester);
    await _login(tester, 'I WANT WORK');
    await tester.tap(find.text('NEXT ➜'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.account_circle));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('🗑️ Delete my account'));
    await tester.tap(find.text('🗑️ Delete my account'));
    await tester.pumpAndSettle();

    expect(find.text('Your consent'), findsOneWidget);
    final deleteButton = find.text('🗑️ DELETE MY ACCOUNT');
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    expect(find.text('Delete my account?'), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('delete_consent')));
    await tester.tap(find.byKey(const Key('delete_consent')));
    await tester.pump();
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('DELETE'));
    await tester.pumpAndSettle();
    expect(find.text('I WANT WORK'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.tap(find.text('I WANT WORK'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '9876543210');
    await tester.pump();
    await tester.tap(find.text('📩 SEND OTP'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('otp_field')), '4725');
    await tester.pumpAndSettle();
    await tester.tap(find.text('✔ CONTINUE'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel account deletion?'), findsOneWidget);
  });
}
