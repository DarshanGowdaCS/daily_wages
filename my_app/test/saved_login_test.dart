import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/app_state.dart';
import 'package:my_app/location_gate.dart';
import 'package:my_app/main.dart';
import 'package:my_app/models.dart';
import 'package:my_app/session_store.dart';
import 'package:my_app/subscription_api.dart';

class _Location extends LocationAccess {
  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<DeviceFix> currentFix() async =>
      (latitude: 28.613939, longitude: 77.209021, accuracyMeters: 20.0);

  @override
  Future<String?> placeName(double latitude, double longitude) async => null;

  @override
  Future<bool> isServiceOn() async => true;

  @override
  Future<LocationPermission> permission() async => LocationPermission.always;
}

Future<AppState> _start(WidgetTester tester, MemorySessionStore store) async {
  locationAccess = _Location();
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  final state = AppState(store: store);
  await state.restore();
  await tester.pumpWidget(KaamNowApp(state: state));
  await tester.pumpAndSettle();
  return state;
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
  if (pickLanguage) {
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('first start asks for role and OTP', (tester) async {
    await _start(tester, MemorySessionStore());
    expect(find.text('I WANT WORK'), findsOneWidget);
  });

  testWidgets('worker stays signed in after the app restarts', (tester) async {
    final store = MemorySessionStore();
    await _start(tester, store);
    await _login(tester, 'I WANT WORK');

    await tester.pumpWidget(const SizedBox());
    final state = await _start(tester, store);
    expect(find.text('Available for Work'), findsOneWidget);
    expect(find.text('English'), findsNothing);
    expect(state.phone, '+91 9876543210');
    expect(state.languageSelected, isTrue);
  });

  testWidgets('language picker returns if the app closed before a choice', (
    tester,
  ) async {
    final store = MemorySessionStore();
    await _start(tester, store);
    await _login(tester, 'I WANT WORK', pickLanguage: false);

    await tester.pumpWidget(const SizedBox());
    await _start(tester, store);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('Available for Work'), findsNothing);
  });

  testWidgets('chosen language is kept for the next login', (tester) async {
    final store = MemorySessionStore();
    await _start(tester, store);
    await _login(tester, 'I WANT WORK', pickLanguage: false);
    await tester.tap(find.text('हिन्दी'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    final state = await _start(tester, store);
    expect(state.language, AppLanguage.hindi);
    expect(find.text('काम के लिए उपलब्ध'), findsOneWidget);
  });

  testWidgets('business stays signed in after the app restarts', (
    tester,
  ) async {
    final store = MemorySessionStore();
    await _start(tester, store);
    await _login(tester, 'I NEED WORKERS');

    await tester.pumpWidget(const SizedBox());
    await _start(tester, store);
    expect(find.text('What work do you need?'), findsOneWidget);
  });

  testWidgets('log out clears the saved login', (tester) async {
    final store = MemorySessionStore();
    await _start(tester, store);
    await _login(tester, 'I WANT WORK');
    await tester.tap(find.byIcon(Icons.account_circle).last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Logout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logout').last);
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await _start(tester, store);
    expect(find.text('I WANT WORK'), findsOneWidget);
  });

  test('profile edits are restored', () async {
    final store = MemorySessionStore();
    AppState(store: store)
      ..signIn('+91 9876543210')
      ..setRole(UserRole.business)
      ..setLanguage(AppLanguage.hindi)
      ..setWorkerName('Anil Kumar')
      ..setDailyRate(950)
      ..setSkills({Skill.painter});
    await Future<void>.delayed(Duration.zero);

    final b = AppState(store: store);
    await b.restore();
    expect(b.isSignedIn, isTrue);
    expect(b.role, UserRole.business);
    expect(b.language, AppLanguage.hindi);
    expect(b.workerName, 'Anil Kumar');
    expect(b.dailyRate, 950);
    expect(b.skills, {Skill.painter});
    expect(b.subscription.state, SubscriptionState.notSubscribed);
  });

  test('signing out removes the saved profile from the device', () async {
    final store = MemorySessionStore();
    final a = AppState(store: store)
      ..signIn('+91 9876543210')
      ..setRole(UserRole.worker)
      ..setAvatarUrl('https://example.test/me.jpg')
      ..setAllowContactSharing(true)
      ..setLanguage(AppLanguage.hindi)
      ..signOut();
    await Future<void>.delayed(Duration.zero);
    expect(a.avatarUrl, isNull);

    final b = AppState(store: store);
    await b.restore();
    expect(b.isSignedIn, isFalse);
    expect(b.phone, isEmpty);
    expect(b.workerName, isNot('Ramesh Kumar'));
    expect(b.avatarUrl, isNull);
    expect(b.allowContactSharing, isFalse);
    expect(b.language, AppLanguage.hindi);
  });

  test('unreadable saved data starts signed out', () async {
    final store = MemorySessionStore()..data = {'phone': 5};
    final state = AppState(store: store);
    await state.restore();
    expect(state.isSignedIn, isFalse);
  });
}
