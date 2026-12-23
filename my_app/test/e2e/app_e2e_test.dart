// End to end: the app's screens against the reference backend in /server.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_app/app_state.dart';
import 'package:my_app/http_backend.dart';
import 'package:my_app/job_request.dart';
import 'package:my_app/main.dart';
import 'package:my_app/models.dart';
import 'package:my_app/screens/business/worker_card.dart';
import 'package:my_app/session_store.dart';
import 'package:my_app/skill_widgets.dart';
import 'package:my_app/worker_directory.dart';

import 'dev_backend.dart';

// Real sockets need real time; the widget clock only moves when pumped.
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('never showed: $finder');
}

Future<void> _settle(WidgetTester tester, [int times = 10]) async {
  for (var i = 0; i < times; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 30));
  }
}

AppState _appFor(String token, UserRole role) {
  final client = backendClient(token);
  return AppState(
      store: MemorySessionStore(),
      workerDirectory: HttpWorkerDirectory(client),
      contactAccess: HttpContactAccessService(client),
      requestApi: HttpRequestApi(client),
      subscriptionApi: HttpSubscriptionApi(client),
    )
    ..signIn('+91 9876543210')
    ..setRole(role)
    ..setLanguage(AppLanguage.english)
    ..setSearchArea(const SearchArea.named('Sector 12'));
}

Future<void> _show(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(KaamNowApp(state: state));
  await _settle(tester);
}

Future<void> _findElectricians(WidgetTester tester) async {
  final card = find.widgetWithText(SkillCard, 'Electrician');
  if (card.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      card,
      300,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.tap(card);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.tap(find.widgetWithText(FilledButton, 'Find Workers'));
}

void main() {
  setUpAll(() => HttpOverrides.global = null);

  setUp(() => startBackend(ttl: 60));
  tearDown(stopBackend);

  Future<void> openRaviDetails(WidgetTester tester) async {
    await _findElectricians(tester);
    await _waitFor(tester, find.text('Ravi Kumar'));
    await tester.tap(
      find
          .descendant(
            of: find.ancestor(
              of: find.text('Ravi Kumar'),
              matching: find.byType(WorkerCard),
            ),
            matching: find.widgetWithText(FilledButton, 'View Details'),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Worker Details'), findsOneWidget);
    expect(find.text('Request Worker'), findsNothing);
  }

  testWidgets('a subscribed business finds a worker and gets the number', (
    tester,
  ) async {
    final state = _appFor('business:b1:subscribed', UserRole.business);
    await _show(tester, state);
    await _findElectricians(tester);

    // Only available workers within 5 km come back from the server.
    await _waitFor(tester, find.text('Ravi Kumar'));
    expect(find.text('Offline Worker'), findsNothing);
    expect(find.text('Manjunath'), findsNothing);
    await openRaviDetails(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Contact'));
    await _waitFor(tester, find.text('Call Now'));
    expect(find.text('Ravi Kumar'), findsWidgets);
    expect(find.text('Mobile number'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Call Now'), findsNothing);
  });

  testWidgets('a business without a plan is sent to the plans', (tester) async {
    final state = _appFor('business:b2', UserRole.business);
    await _show(tester, state);
    await openRaviDetails(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Contact'));
    await _waitFor(tester, find.text('Choose Your Plan'));
    await _waitFor(tester, find.text('Quarterly'));
    expect(find.text('Call Now'), findsNothing);
    expect(find.text('Recommended'), findsOneWidget);
  });

  testWidgets('worker sees the request live and accepts it', (tester) async {
    final state = _appFor('worker:1', UserRole.worker);
    await _show(tester, state);

    final business = HttpRequestApi(backendClient('business:b7'));
    final created = await tester.runAsync(
      () => business.create(
        workerId: 1,
        skill: Skill.electrician,
        area: const SearchArea.named('Sector 12'),
        idempotencyKey: 'ui-e2e-key-0001',
      ),
    );

    await _waitFor(tester, find.text('Business b7'));
    expect(find.text('Needs Electrician'), findsOneWidget);
    expect(find.text('Near Sector 12'), findsOneWidget);
    expect(find.textContaining('+91 0'), findsNothing);

    await tester.tap(find.text('Accept'));
    await _waitFor(tester, find.textContaining('You accepted'));
    expect(find.text('Business b7'), findsNothing);

    final after = await tester.runAsync(() => business.get(created!.id));
    expect(after!.status, RequestStatus.accepted);
  });

  testWidgets('worker declines and the business sees Declined', (tester) async {
    final state = _appFor('worker:1', UserRole.worker);
    await _show(tester, state);

    final business = HttpRequestApi(backendClient('business:b8'));
    final created = await tester.runAsync(
      () => business.create(
        workerId: 1,
        skill: Skill.electrician,
        area: const SearchArea.named('Sector 12'),
        idempotencyKey: 'ui-e2e-key-0002',
      ),
    );
    await _waitFor(tester, find.text('Business b8'));
    await tester.tap(find.text('Decline'));
    await _settle(tester, 20);

    expect(find.text('Business b8'), findsNothing);
    final after = await tester.runAsync(() => business.get(created!.id));
    expect(after!.status, RequestStatus.declined);
  });
}
