import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/account_api.dart';
import 'package:my_app/app_state.dart';
import 'package:my_app/main.dart';
import 'package:my_app/models.dart';
import 'package:my_app/session_store.dart';
import 'package:my_app/screens/business/worker_card.dart';
import 'package:my_app/skill_widgets.dart';
import 'package:my_app/worker_directory.dart';

import 'fake_request_api.dart';

// Mohan Lal, the demo mason, is available and has id 1 in the demo directory.
const _worker = 'Mohan Lal';

late FakeRequestApi _api;
late AppState _state;

Future<void> _pump(WidgetTester tester, [int times = 12]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(
  WidgetTester tester, {
  required UserRole role,
  bool withApi = true,
}) async {
  _api = FakeRequestApi();
  _state =
      AppState(store: MemorySessionStore(), requestApi: withApi ? _api : null)
        ..signIn('+91 9876543210')
        ..setRole(role)
        ..setLanguage(AppLanguage.english)
        ..setSearchArea(const SearchArea.named('Sector 12'));
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(KaamNowApp(state: _state));
  await tester.pumpAndSettle();
}

Future<void> _openDetails(WidgetTester tester) async {
  final mason = find.widgetWithText(SkillCard, 'Mason');
  if (mason.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      mason,
      300,
      scrollable: find.byType(Scrollable).first,
    );
  }
  if (mason.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(mason);
    await tester.pumpAndSettle();
  }
  await tester.tap(mason);
  await _pump(tester, 2);
  await tester.tap(find.widgetWithText(FilledButton, 'Find Workers'));
  await tester.pumpAndSettle();
  final details = find.descendant(
    of: find.ancestor(
      of: find.text(_worker),
      matching: find.byType(WorkerCard),
    ),
    matching: find.widgetWithText(FilledButton, 'View Details'),
  );
  await tester.tap(details.first);
  await tester.pumpAndSettle();
}

Finder get _request => find.widgetWithText(FilledButton, 'Request Worker');

void main() {
  group('business worker details', () {
    testWidgets('offer Contact and no way to request the worker', (
      tester,
    ) async {
      await _open(tester, role: UserRole.business);
      await _openDetails(tester);

      expect(find.text('Worker Details'), findsOneWidget);
      expect(find.text('Contact'), findsOneWidget);
      expect(_request, findsNothing);
      expect(find.text('Request Again'), findsNothing);
      expect(_api.creates, 0);
      expect(find.textContaining('+91 9'), findsNothing);
    });
  });

  group('worker job requests', () {
    final pending = jobRequest(details: 'Fix the tap');

    testWidgets('accept sends one answer and removes the card', (tester) async {
      _api = FakeRequestApi()..incomingList = [pending];
      await _openWorker(tester);

      expect(find.text('Job Requests'), findsOneWidget);
      expect(find.text('Sharma Builders'), findsOneWidget);
      expect(find.text('Needs Plumber'), findsOneWidget);
      expect(find.text('Near Sector 12'), findsOneWidget);
      expect(find.text('Fix the tap'), findsOneWidget);
      expect(_api.responses, isEmpty);
      expect(
        tester.getSize(find.widgetWithText(FilledButton, 'Accept')).height,
        greaterThanOrEqualTo(56),
      );

      await tester.tap(find.text('Accept'));
      await _pump(tester);
      expect(_api.responses, [(id: 'r1', accept: true)]);
      expect(find.text('Sharma Builders'), findsNothing);
      expect(
        find.text('You accepted the request from Sharma Builders.'),
        findsOneWidget,
      );
    });

    testWidgets('decline sends a decline', (tester) async {
      _api = FakeRequestApi()..incomingList = [pending];
      await _openWorker(tester);
      await tester.tap(find.text('Decline'));
      await _pump(tester);
      expect(_api.responses, [(id: 'r1', accept: false)]);
      expect(find.text('Sharma Builders'), findsNothing);
    });

    testWidgets('a failed answer keeps the card', (tester) async {
      _api = FakeRequestApi()
        ..incomingList = [pending]
        ..respondError = const AccountApiException(AccountError.failed);
      await _openWorker(tester);
      await tester.tap(find.text('Accept'));
      await _pump(tester);
      expect(
        find.text('Could not send your answer. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Sharma Builders'), findsOneWidget);
    });

    testWidgets('nothing runs or shows while the worker is unavailable', (
      tester,
    ) async {
      _api = FakeRequestApi()..incomingList = [pending];
      await _openWorker(tester);
      expect(find.text('Sharma Builders'), findsOneWidget);

      await _state.setAvailable(false);
      await _pump(tester, 3);
      expect(find.text('Sharma Builders'), findsNothing);
      expect(find.text('Job Requests'), findsNothing);
    });

    testWidgets('a load failure offers Retry', (tester) async {
      _api = FakeRequestApi()
        ..incomingError = const AccountApiException(AccountError.failed);
      await _openWorker(tester);
      expect(find.text('Could not load job requests.'), findsOneWidget);

      _api.incomingError = null;
      _api.incomingList = [pending];
      await tester.tap(find.text('Retry'));
      await _pump(tester);
      expect(find.text('Sharma Builders'), findsOneWidget);
    });

    testWidgets('demo mode shows nothing and no error', (tester) async {
      await _open(tester, role: UserRole.worker, withApi: false);
      expect(find.text('Job Requests'), findsNothing);
      expect(find.text('Could not load job requests.'), findsNothing);
    });
  });
}

Future<void> _openWorker(WidgetTester tester) async {
  _state = AppState(store: MemorySessionStore(), requestApi: _api)
    ..signIn('+91 9876543210')
    ..setRole(UserRole.worker)
    ..setLanguage(AppLanguage.english);
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(KaamNowApp(state: _state));
  await _pump(tester);
}
