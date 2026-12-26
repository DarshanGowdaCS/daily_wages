import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:zludo/app_state.dart';
import 'package:zludo/main.dart';
import 'package:zludo/models.dart';
import 'package:zludo/session_store.dart';
import 'package:zludo/worker_api.dart';

class _Api implements WorkerApi {
  bool fail = false;
  Completer<void>? gate;
  bool? lastAvailable;
  Set<Skill>? lastSkills;

  Future<void> _call() async {
    await gate?.future;
    if (fail) throw Exception('offline');
  }

  @override
  Future<void> updateAvailability({required bool available}) async {
    await _call();
    lastAvailable = available;
  }

  @override
  Future<void> updateSkills(Set<Skill> skills) async {
    await _call();
    lastSkills = skills;
  }
}

late _Api _api;
late MemorySessionStore _store;
late AppState _state;

Future<void> _openHome(WidgetTester tester) async {
  _api = _Api();
  _store = MemorySessionStore();
  _state = AppState(store: _store, workerApi: _api)
    ..signIn('+91 9876543210')
    ..setRole(UserRole.worker)
    ..setLanguage(AppLanguage.english);
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ZludoApp(state: _state));
  await tester.pumpAndSettle();
}

void main() {
  group('availability', () {
    test('success is kept and saved to the device', () async {
      final api = _Api();
      final store = MemorySessionStore();
      final app = AppState(store: store, workerApi: api);

      expect(await app.setAvailable(false), isTrue);
      expect(app.available, isFalse);
      expect(api.lastAvailable, isFalse);
      expect(store.data!['available'], isFalse);
    });

    test(
      'being available is what lets subscribed businesses see the number',
      () async {
        final app = AppState(workerApi: _Api());

        expect(await app.setAvailable(false), isTrue);
        expect(app.allowContactSharing, isFalse);
        expect(await app.setAvailable(true), isTrue);
        expect(app.allowContactSharing, isTrue);
      },
    );

    test('failure rolls back to the previous value', () async {
      final api = _Api()..fail = true;
      final app = AppState(workerApi: api);

      expect(await app.setAvailable(false), isFalse);
      expect(app.available, isTrue);
      expect(app.availabilityBusy, isFalse);
    });

    test('shows the new value at once and ignores taps while busy', () async {
      final api = _Api()..gate = Completer<void>();
      final app = AppState(workerApi: api);

      final first = app.setAvailable(false);
      expect(app.available, isFalse);
      expect(app.availabilityBusy, isTrue);
      expect(await app.setAvailable(true), isFalse);
      expect(app.available, isFalse);

      api.gate!.complete();
      expect(await first, isTrue);
      expect(app.availabilityBusy, isFalse);
    });
  });

  group('skills', () {
    test('empty selection is rejected', () async {
      final api = _Api();
      final app = AppState(workerApi: api);
      expect(await app.saveSkills({}), isFalse);
      expect(api.lastSkills, isNull);
    });

    test('failed save keeps the old skills', () async {
      final app = AppState(workerApi: _Api()..fail = true);
      final before = {...app.skills};
      expect(await app.saveSkills({Skill.welder}), isFalse);
      expect(app.skills, before);
    });

    test('saved skills are restored after restart', () async {
      final store = MemorySessionStore();
      final a = AppState(store: store, workerApi: _Api());
      await a.saveSkills({Skill.welder, Skill.driver});

      final b = AppState(store: store);
      await b.restore();
      expect(b.skills, {Skill.welder, Skill.driver});
    });
  });

  group('home screen', () {
    testWidgets('shows only the toggle, skills and plus button', (
      tester,
    ) async {
      await _openHome(tester);

      expect(find.text('Available for Work'), findsOneWidget);
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('My Skills'), findsOneWidget);
      expect(find.text('Mason'), findsOneWidget);
      expect(find.text('Helper'), findsOneWidget);
      expect(find.text('Painter'), findsNothing);
      expect(find.byIcon(Icons.add), findsOneWidget);
    });

    testWidgets('toggle switches status and saves it', (tester) async {
      await _openHome(tester);

      await tester.tap(find.text('Available for Work'));
      await tester.pumpAndSettle();
      expect(find.text('Not Available'), findsOneWidget);
      expect(_api.lastAvailable, isFalse);
      expect(_store.data!['available'], isFalse);
    });

    testWidgets('toggle shows progress while the request is pending', (
      tester,
    ) async {
      await _openHome(tester);
      _api.gate = Completer<void>();

      await tester.tap(find.text('Available for Work'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Not Available'), findsOneWidget);

      _api.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('failed change reverts and can be retried', (tester) async {
      await _openHome(tester);
      _api.fail = true;

      await tester.tap(find.text('Available for Work'));
      await tester.pumpAndSettle();
      expect(find.text('Available'), findsOneWidget);
      expect(find.textContaining('Could not update'), findsOneWidget);

      _api.fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Not Available'), findsOneWidget);
      expect(_api.lastAvailable, isFalse);
    });

    testWidgets('skills can be added and removed from the selection screen', (
      tester,
    ) async {
      await _openHome(tester);

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(find.text('Save Skills'), findsOneWidget);

      await tester.tap(find.text('Painter'));
      await tester.tap(find.text('Mason'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Skills'));
      await tester.pumpAndSettle();

      expect(find.text('Save Skills'), findsNothing);
      expect(find.text('Painter'), findsOneWidget);
      expect(find.text('Mason'), findsNothing);
      expect(_state.skills, {Skill.helper, Skill.painter});
      expect(_api.lastSkills, {Skill.helper, Skill.painter});
    });

    testWidgets('empty selection is not saved', (tester) async {
      await _openHome(tester);

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mason'));
      await tester.tap(find.text('Helper'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Skills'));
      await tester.pumpAndSettle();

      expect(find.text('Select at least one skill'), findsOneWidget);
      expect(find.text('Save Skills'), findsOneWidget);
      expect(_state.skills, {Skill.mason, Skill.helper});
    });

    testWidgets('failed save stays on the selection screen', (tester) async {
      await _openHome(tester);
      _api.fail = true;

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Painter'));
      await tester.tap(find.text('Save Skills'));
      await tester.pumpAndSettle();

      expect(find.text('Could not save. Try again.'), findsOneWidget);
      expect(_state.skills, {Skill.mason, Skill.helper});
    });

    testWidgets('large font scale does not overflow', (tester) async {
      await _openHome(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
