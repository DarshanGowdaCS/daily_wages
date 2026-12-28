import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'package:zludo/account_api.dart';
import 'package:zludo/app_state.dart';
import 'package:zludo/contact_access.dart';
import 'package:zludo/location_gate.dart';
import 'package:zludo/main.dart';
import 'package:zludo/models.dart';
import 'package:zludo/screens/business/worker_card.dart';
import 'package:zludo/search_map.dart';
import 'package:zludo/session_store.dart';
import 'package:zludo/subscription_api.dart';
import 'package:zludo/skill_widgets.dart';
import 'package:zludo/worker_directory.dart';
import 'package:zludo/worker_search.dart';

class _Dialer extends PhoneDialer {
  final dialed = <String>[];

  @override
  Future<bool> dial(String number) async {
    dialed.add(number);
    return true;
  }
}

class _Location extends LocationAccess {
  bool allowed = true;
  bool alreadyAllowed = false;
  bool serviceOn = true;
  bool blocked = false;
  int permissionAsked = 0;
  int fixCalls = 0;
  Object? fixError;
  double accuracy = 20;
  Completer<void>? gate;
  String? place;
  final opened = <String>[];
  EnableResult enable = EnableResult.unsupported;
  int enableCalls = 0;

  @override
  Future<bool> isServiceOn() async => serviceOn;

  @override
  Future<EnableResult> requestEnableService() async {
    enableCalls++;
    if (enable == EnableResult.enabled) serviceOn = true;
    return enable;
  }

  @override
  Future<LocationPermission> permission() async {
    permissionAsked++;
    if (blocked) return LocationPermission.deniedForever;
    return allowed ? LocationPermission.whileInUse : LocationPermission.denied;
  }

  @override
  Future<bool> hasPermission() async => alreadyAllowed;

  @override
  Future<void> openLocationSettings() async => opened.add('location');

  @override
  Future<void> openAppSettings() async => opened.add('app');

  @override
  Future<DeviceFix> currentFix() async {
    fixCalls++;
    await gate?.future;
    final error = fixError;
    if (error != null) throw error;
    return (
      latitude: 28.613939,
      longitude: 77.209021,
      accuracyMeters: accuracy,
    );
  }

  @override
  Future<String?> placeName(double latitude, double longitude) async => place;
}

/// Records every query; can hold answers back, fail, or never answer.
class _Directory implements WorkerDirectory {
  _Directory(this.workers);

  List<AvailableWorker> workers;
  bool fail = false;
  bool never = false;

  /// While set, calls wait for it before answering.
  Completer<void>? gate;
  final queries = <WorkerQuery>[];
  final cursors = <String?>[];

  @override
  Future<List<Skill>> fetchSkills() async => Skill.workerOptions;

  @override
  Future<WorkerPage> searchWorkers(
    WorkerQuery query, {
    String? cursor,
    int pageSize = 10,
  }) async {
    queries.add(query);
    cursors.add(cursor);
    if (never) await Completer<void>().future;
    if (gate != null) await gate!.future;
    if (fail) throw const AccountApiException(AccountError.network);
    final start = int.tryParse(cursor ?? '') ?? 0;
    final end = (start + pageSize).clamp(0, workers.length);
    return WorkerPage(
      workers.sublist(start, end),
      nextCursor: end < workers.length ? '$end' : null,
    );
  }
}

class _FailingAccess implements ContactAccessService {
  @override
  Future<ContactAccessResult> requestContact(int workerId) async =>
      throw const AccountApiException(AccountError.network);
}

class _FakeMap extends SearchMapProvider {
  final seen = <SearchMapData>[];

  @override
  Widget build(BuildContext context, SearchMapData data) {
    seen.add(data);
    return const SizedBox.expand(key: ValueKey('fake_map'));
  }
}

late _Dialer _dialer;
late _Location _location;
late MemorySessionStore _store;
late AppState _state;

Future<void> _open(
  WidgetTester tester, {
  WorkerDirectory? directory,
  ContactAccessService? access,
  bool withArea = true,
  bool permitted = false,
  bool startup = false,
  bool serviceOn = true,
  bool allowed = true,
  EnableResult enable = EnableResult.unsupported,
  AppLanguage language = AppLanguage.english,
  double textScale = 1,
}) async {
  _dialer = _Dialer();
  _location = _Location()
    ..alreadyAllowed = permitted
    ..serviceOn = serviceOn
    ..allowed = allowed
    ..enable = enable;
  _store = MemorySessionStore();
  phoneDialer = _dialer;
  locationAccess = _location;
  final map = searchMapProvider;
  addTearDown(() => searchMapProvider = map);
  _state =
      AppState(store: _store, workerDirectory: directory, contactAccess: access)
        ..signIn('+91 9876543210')
        ..setRole(UserRole.business)
        ..setLanguage(language);
  if (withArea) _state.setSearchArea(const SearchArea.named('Sector 12'));
  // Most tests start from the home screen before location was offered.
  _state.locationOffered = !startup;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ZludoApp(state: _state));
  await tester.pumpAndSettle();
}

// A text field's caret blinks forever, so pumpAndSettle would time out.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find.byType(Scrollable).first,
    );
  }
  // Scrolling needlessly would push the header out of the lazy list.
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await _settle(tester);
}

Finder _skill(String label) => find.widgetWithText(SkillCard, label);

Future<void> _select(WidgetTester tester, List<String> labels) async {
  for (final label in labels) {
    await _tapVisible(tester, _skill(label));
  }
}

Finder get _findButton => find.widgetWithText(FilledButton, 'Find Workers');

/// Picks skills and taps Find Workers, then lets the search finish.
Future<void> _search(
  WidgetTester tester,
  List<String> labels, {
  Finder? button,
}) async {
  await _select(tester, labels);
  await tester.tap(button ?? _findButton);
  await tester.pumpAndSettle();
}

Finder _viewDetailsFor(String worker) => find.descendant(
  of: find.ancestor(of: find.text(worker), matching: find.byType(WorkerCard)),
  matching: find.byType(FilledButton),
);

Future<void> _openDetails(WidgetTester tester, String worker) async {
  await _tapVisible(tester, _viewDetailsFor(worker));
  await tester.pumpAndSettle();
}

Finder get _contact => find.widgetWithText(FilledButton, 'Contact');

// The skills sheet scrolls; the heading and the count sit at its top.
Future<void> _toTop(WidgetTester tester) async {
  tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position
      .jumpTo(0);
  await tester.pump();
}

AvailableWorker _w(
  int id, {
  Skill skill = Skill.mason,
  List<Skill> other = const [],
  double km = 1,
  String? name,
  bool available = true,
}) => AvailableWorker(
  id: id,
  name: name ?? 'Worker $id',
  skill: skill,
  otherSkills: other,
  distanceKm: km,
  availableToday: available,
);

Future<List<String>> _names(
  List<Skill> skills, {
  int radius = 5,
  int pageSize = 50,
}) async {
  final page = await DemoWorkerDirectory().searchWorkers(
    WorkerQuery(
      area: const SearchArea.named('x'),
      skills: skills,
      radiusKm: radius,
    ),
    pageSize: pageSize,
  );
  return [for (final w in page.workers) w.name];
}

void main() {
  group('multi-skill directory', () {
    test('a query names the skills by id', () {
      const q = WorkerQuery(
        area: SearchArea.named('x'),
        skills: [Skill.electrician, Skill.plumber],
      );
      expect(q.skillIds, ['electrician', 'plumber']);
      expect(q.radiusKm, 5);
    });

    test(
      'matches workers with ANY skill, best match first, no repeats',
      () async {
        final names = await _names([
          Skill.electrician,
          Skill.plumber,
        ], radius: 20);
        // Sunil has both skills, so he leads despite being far away.
        expect(names, ['Sunil Verma', 'Rajesh Mishra', 'Deepak Chavan']);
      },
    );

    test(
      'only lists workers inside the radius and who are available',
      () async {
        expect(await _names([Skill.electrician, Skill.plumber]), [
          'Rajesh Mishra',
          'Deepak Chavan',
        ]);
        expect(await _names([Skill.mason, Skill.painter]), [
          'Mohan Lal',
          'Gopal Nair',
          'Vijay Singh',
          'Harish Gowda',
        ]);
      },
    );

    test('pages with a cursor until the last page', () async {
      final dir = DemoWorkerDirectory();
      const q = WorkerQuery(
        area: SearchArea.named('x'),
        skills: Skill.workerOptions,
        radiusKm: 20,
      );
      final all = <int>[];
      String? cursor;
      do {
        final page = await dir.searchWorkers(q, cursor: cursor, pageSize: 4);
        all.addAll(page.workers.map((w) => w.id));
        cursor = page.nextCursor;
      } while (cursor != null);
      expect(all.toSet(), hasLength(all.length));
      expect(all.length, greaterThan(8));
    });

    test('worker lists only the skills that were searched', () {
      final w = _w(1, skill: Skill.electrician, other: [Skill.plumber]);
      expect(w.matching({Skill.plumber, Skill.painter}), [Skill.plumber]);
      expect(w.matchCount({Skill.electrician, Skill.plumber}), 2);
    });

    test('device coordinates are rounded to about one kilometre', () {
      final area = SearchArea.near(28.613939, 77.209021);
      expect(area.latitude, 28.61);
      expect(area.longitude, 77.21);
    });
  });

  group('WorkerSearch', () {
    WorkerSearch make(
      _Directory dir, {
      Duration timeout = const Duration(seconds: 5),
    }) {
      final s = WorkerSearch(
        directory: dir,
        skills: const [Skill.electrician, Skill.plumber],
        area: const SearchArea.named('a'),
        timeout: timeout,
      );
      addTearDown(s.dispose);
      return s;
    }

    test('moves from preparing to searching to found', () async {
      final dir = _Directory([_w(1), _w(2)])..gate = Completer<void>();
      final s = make(dir);
      final phases = <SearchPhase>[s.phase];
      s.addListener(() => phases.add(s.phase));
      final run = s.start();
      expect(s.phase, SearchPhase.searching);
      dir.gate!.complete();
      await run;
      expect(phases, [
        SearchPhase.preparing,
        SearchPhase.searching,
        SearchPhase.found,
      ]);
      expect(s.items, hasLength(2));
      expect(dir.queries.single.skillIds, ['electrician', 'plumber']);
    });

    test(
      'no workers is an empty result with a larger radius to offer',
      () async {
        final dir = _Directory([]);
        final s = make(dir);
        await s.start();
        expect(s.phase, SearchPhase.empty);
        expect(s.largerRadiusKm, 10);

        await s.searchLarger();
        expect(dir.queries.last.radiusKm, 10);
        expect(s.largerRadiusKm, 20);
        await s.searchLarger();
        expect(dir.queries.last.radiusKm, 20);
        expect(s.largerRadiusKm, isNull);
        expect(s.phase, SearchPhase.empty);
      },
    );

    test('a failure can be retried', () async {
      final dir = _Directory([_w(1)])..fail = true;
      final s = make(dir);
      await s.start();
      expect(s.phase, SearchPhase.failed);
      expect(s.error, isA<AccountApiException>());
      dir.fail = false;
      await s.start();
      expect(s.phase, SearchPhase.found);
    });

    test('never waits forever', () async {
      final dir = _Directory([_w(1)])..never = true;
      final s = make(dir, timeout: const Duration(milliseconds: 30));
      await s.start();
      expect(s.phase, SearchPhase.failed);
      expect(s.error, isA<TimeoutException>());
    });

    test('a cancelled search ignores the late answer', () async {
      final dir = _Directory([_w(1)])..gate = Completer<void>();
      final s = make(dir);
      final run = s.start();
      s.cancel();
      dir.gate!.complete();
      await run;
      expect(s.phase, SearchPhase.cancelled);
      expect(s.items, isEmpty);
    });

    test('loads further pages without repeating a worker', () async {
      final dir = _Directory([for (var i = 1; i <= 25; i++) _w(i)]);
      final s = make(dir);
      await s.start();
      expect(s.items, hasLength(10));
      // A server that repeats a worker across pages must not show them twice.
      dir.workers = [...dir.workers]..insert(10, _w(10));
      await s.loadMore();
      await s.loadMore();
      expect(s.items.map((w) => w.id).toSet(), hasLength(s.items.length));
      expect(dir.cursors.first, isNull);
      expect(dir.cursors.skip(1), ['10', '20']);
    });

    test('hides a worker who turned unavailable', () async {
      final dir = _Directory([_w(1), _w(2, available: false), _w(3)]);
      final s = make(dir);
      await s.start();
      expect(s.items.map((w) => w.id), [1, 3]);
    });

    test('refresh follows availability and keeps results on failure', () async {
      final dir = _Directory([_w(1), _w(2)]);
      final s = make(dir);
      await s.start();
      dir.workers = [_w(1)];
      await s.refresh();
      expect(s.items.map((w) => w.id), [1]);

      dir.fail = true;
      await s.refresh();
      expect(s.phase, SearchPhase.found);
      expect(s.items.map((w) => w.id), [1]);
    });
  });

  group('privacy of the saved session', () {
    test('keeps a chosen area name but never device coordinates', () async {
      final store = MemorySessionStore();
      final app = AppState(store: store)
        ..signIn('+91 9876543210')
        ..setRole(UserRole.business);
      app.setSearchArea(const SearchArea.named('Rampur'));
      expect(store.data!['searchAreaName'], 'Rampur');

      app.setSearchArea(SearchArea.near(28.613939, 77.209021));
      expect(store.data!['searchAreaName'], isNull);
      final saved = jsonEncode(store.data);
      expect(saved, isNot(contains('28.6')));
      expect(saved, isNot(contains('77.2')));

      app.setSearchArea(const SearchArea.named('Rampur'));
      final restored = AppState(store: store);
      await restored.restore();
      expect(restored.searchArea, const SearchArea.named('Rampur'));

      app.signOut();
      expect(app.searchArea, isNull);
    });
  });

  group('home', () {
    testWidgets('has only location, skills and Find Workers', (tester) async {
      await _open(tester);

      expect(find.text('Search location'), findsOneWidget);
      expect(find.text('Sector 12'), findsOneWidget);
      expect(find.text('What work do you need?'), findsOneWidget);
      expect(find.text('You can choose more than one.'), findsOneWidget);
      for (final label in ['Electrician', 'Plumber', 'Painter', 'Carpenter']) {
        expect(_skill(label), findsOneWidget);
      }
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('Sharma Builders'), findsNothing);
      expect(find.textContaining('Not subscribed'), findsNothing);
      for (final label in ['Find Workers', 'Subscription', 'Profile']) {
        expect(find.text(label), findsWidgets);
      }
    });

    testWidgets('skills are a two column grid', (tester) async {
      await _open(tester);
      final a = tester.getTopLeft(_skill('Electrician'));
      final b = tester.getTopLeft(_skill('Plumber'));
      final c = tester.getTopLeft(_skill('Painter'));
      expect(a.dy, b.dy);
      expect(a.dx, isNot(b.dx));
      expect(c.dy, greaterThan(a.dy));
    });

    testWidgets('Find Workers needs at least one skill', (tester) async {
      await _open(tester);
      expect(tester.widget<FilledButton>(_findButton).onPressed, isNull);

      await _select(tester, ['Electrician']);
      expect(tester.widget<FilledButton>(_findButton).onPressed, isNotNull);

      await _select(tester, ['Electrician']);
      expect(tester.widget<FilledButton>(_findButton).onPressed, isNull);
    });

    testWidgets('several skills can be picked, counted and removed', (
      tester,
    ) async {
      await _open(tester);
      bool selected(String l) => tester.widget<SkillCard>(_skill(l)).selected;

      await _select(tester, ['Electrician']);
      await _toTop(tester);
      expect(find.text('1 Skill Selected'), findsOneWidget);
      await _select(tester, ['Plumber', 'Painter']);
      await _toTop(tester);
      expect(find.text('3 Skills Selected'), findsOneWidget);
      expect(selected('Electrician'), isTrue);
      expect(selected('Plumber'), isTrue);
      expect(selected('Painter'), isTrue);
      expect(selected('Carpenter'), isFalse);

      await _select(tester, ['Plumber']);
      await _toTop(tester);
      expect(find.text('2 Skills Selected'), findsOneWidget);
      expect(selected('Plumber'), isFalse);
    });

    testWidgets('selected skills are announced to screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      await _select(tester, ['Electrician']);
      expect(
        tester.getSemantics(_skill('Electrician')),
        matchesSemantics(
          label: 'Electrician',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('uses the selected language', (tester) async {
      await _open(tester, language: AppLanguage.hindi);
      expect(find.text('आपको कौन सा काम चाहिए?'), findsOneWidget);
      expect(_skill(Skill.electrician.label(AppLanguage.hindi)), findsOne);
    });

    testWidgets('large text does not overflow', (tester) async {
      await _open(tester, textScale: 2);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      await _toTop(tester);
      await _select(tester, ['Electrician', 'Plumber']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a map leads the screen and moving it sets the area', (
      tester,
    ) async {
      final map = _FakeMap();
      searchMapProvider = map;
      await _open(tester, withArea: false);
      searchMapProvider = map;
      await tester.pump();

      expect(find.byKey(const ValueKey('fake_map')), findsOneWidget);
      final data = map.seen.last;
      expect(data.radiusKm, 5);
      expect(data.interactive, isTrue);
      expect(data.markers, isEmpty);
      expect(_location.permissionAsked, 0);

      data.onCenterChanged!(28.7, 77.1);
      await tester.pump();
      expect(_state.searchArea?.latitude, 28.7);
      expect(find.text('Pinned location'), findsOneWidget);
    });

    testWidgets('the locate button asks for the location only when tapped', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      expect(_location.permissionAsked, 0);
      await tester.tap(find.byIcon(Icons.my_location));
      await _settle(tester);
      expect(_location.permissionAsked, 1);
      expect(_state.searchArea?.latitude, 28.61);
      expect(find.text('Near me'), findsOneWidget);
    });

    testWidgets('the skills sheet can be dragged up', (tester) async {
      await _open(tester);
      final before = tester.getTopLeft(_skill('Electrician')).dy;
      await tester.drag(
        find.text('What work do you need?'),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(_skill('Electrician')).dy, lessThan(before));
    });

    testWidgets('location is not requested until the user asks', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      expect(find.text('Select location'), findsOneWidget);
      expect(_location.permissionAsked, 0);
    });

    testWidgets('an already given permission fills in the area quietly', (
      tester,
    ) async {
      await _open(tester, withArea: false, permitted: true, startup: true);
      expect(_location.permissionAsked, 0);
      expect(_state.searchArea?.latitude, 28.61);
      expect(find.text('Near me'), findsOneWidget);
    });
  });

  group('location at start', () {
    testWidgets('nothing is asked when a place is already chosen', (
      tester,
    ) async {
      await _open(tester, startup: true);
      expect(_location.permissionAsked, 0);
      expect(find.text('Sector 12'), findsOneWidget);
      expect(find.text('Turn On Location'), findsNothing);
    });

    testWidgets('missing permission is requested once and the area is set', (
      tester,
    ) async {
      await _open(tester, withArea: false, startup: true);
      expect(_location.permissionAsked, 1);
      expect(_location.fixCalls, 1);
      expect(_state.searchArea?.latitude, 28.61);
      expect(find.text('Near me'), findsOneWidget);
      expect(find.text('Allow Location Access'), findsNothing);
    });

    testWidgets('turning location on from the sheet opens the home map', (
      tester,
    ) async {
      await _open(
        tester,
        withArea: false,
        startup: true,
        serviceOn: false,
        enable: EnableResult.enabled,
      );
      expect(find.text('Turn On Location'), findsNWidgets(2));
      expect(_location.fixCalls, 0);
      expect(_location.permissionAsked, 0);
      expect(_state.searchArea, isNull);

      await tester.tap(find.widgetWithText(FilledButton, 'Turn On Location'));
      await _settle(tester);
      expect(_location.enableCalls, 1);
      expect(_state.searchArea?.latitude, 28.61);
      expect(find.text('Near me'), findsOneWidget);
      expect(find.text('Turn On Location'), findsNothing);
    });

    testWidgets('a denied permission is not asked for again by itself', (
      tester,
    ) async {
      await _open(tester, withArea: false, startup: true, allowed: false);
      expect(_location.permissionAsked, 1);
      expect(find.text('Allow Location Access'), findsOneWidget);

      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      await tester.tap(find.byIcon(Icons.workspace_premium));
      await _settle(tester);
      await tester.tap(find.byIcon(Icons.search));
      await _settle(tester);
      expect(_location.permissionAsked, 1);
      expect(find.text('Allow Location Access'), findsNothing);
    });

    testWidgets('choosing manually from the start sheet opens the area sheet', (
      tester,
    ) async {
      await _open(tester, withArea: false, startup: true, allowed: false);
      await tester.tap(find.text('Choose Location Manually'));
      await _settle(tester);
      expect(find.text('Which area?'), findsOneWidget);
      expect(_state.searchArea, isNull);
    });
  });

  group('location', () {
    testWidgets('the area can be changed from the selector', (tester) async {
      await _open(tester);
      await tester.tap(find.text('Sector 12'));
      await _settle(tester);
      expect(find.text('Which area?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Ring Road');
      await tester.pump();
      await tester.tap(find.text('Show workers'));
      await tester.pumpAndSettle();

      expect(find.text('Ring Road'), findsOneWidget);
      expect(_state.searchArea, const SearchArea.named('Ring Road'));
      expect(_store.data!['searchAreaName'], 'Ring Road');
    });

    testWidgets('Find Workers asks for the area when there is none', (
      tester,
    ) async {
      final dir = _Directory([_w(1, skill: Skill.electrician)]);
      await _open(tester, directory: dir, withArea: false);
      await _select(tester, ['Electrician']);
      await tester.tap(_findButton);
      await _settle(tester);
      expect(find.text('Which area?'), findsOneWidget);
      expect(dir.queries, isEmpty);

      await tester.enterText(find.byType(TextField), 'Rampur');
      await tester.pump();
      await tester.tap(find.text('Show workers'));
      await tester.pumpAndSettle();

      expect(find.text('Workers Found'), findsOneWidget);
      expect(dir.queries.single.area, const SearchArea.named('Rampur'));
    });

    testWidgets('using the device location sends only a rounded area', (
      tester,
    ) async {
      final dir = _Directory([_w(1, skill: Skill.electrician)]);
      await _open(tester, directory: dir, withArea: false);
      await _select(tester, ['Electrician']);
      await tester.tap(_findButton);
      await _settle(tester);
      expect(_location.permissionAsked, 0);

      await tester.tap(find.text('Use my location'));
      await tester.pumpAndSettle();
      expect(_location.permissionAsked, 1);
      final area = dir.queries.single.area;
      expect(area.latitude, 28.61);
      expect(area.longitude, 77.21);
      expect(jsonEncode(_store.data), isNot(contains('28.6')));
    });

    testWidgets('denied permission falls back to typing the area', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.allowed = false;
      await _select(tester, ['Electrician']);
      await tester.tap(_findButton);
      await _settle(tester);

      await tester.tap(find.text('Use my location'));
      await _settle(tester);
      expect(
        find.text('Allow location access to find nearby workers.'),
        findsOneWidget,
      );
    });
  });

  group('use my location', () {
    final dir = _Directory([_w(1, skill: Skill.electrician)]);

    Future<void> tapLocate(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.my_location));
      await _settle(tester);
    }

    testWidgets('moves the map, names the area and searches the skills', (
      tester,
    ) async {
      final map = _FakeMap();
      searchMapProvider = map;
      final dir = _Directory([_w(1, skill: Skill.electrician)]);
      await _open(tester, directory: dir, withArea: false);
      searchMapProvider = map;
      await _select(tester, ['Electrician']);
      await tester.pump();
      _location.place = 'Connaught Place';

      await tapLocate(tester);
      await tester.pumpAndSettle();

      final query = dir.queries.single;
      expect(query.area.latitude, 28.61);
      expect(query.area.longitude, 77.21);
      expect(query.skills, [Skill.electrician]);
      expect(query.radiusKm, 5);
      expect(_location.fixCalls, 1);
      expect(_state.searchArea?.label, 'Connaught Place');
      expect(find.text('Workers Found'), findsOneWidget);
    });

    testWidgets('without skills it shows the area and waits for skills', (
      tester,
    ) async {
      await _open(tester, directory: dir, withArea: false);
      _location.place = 'Connaught Place';
      await tapLocate(tester);
      await tester.pumpAndSettle();

      expect(dir.queries, isEmpty);
      expect(find.text('Connaught Place'), findsOneWidget);
      expect(find.text('Workers Found'), findsNothing);
    });

    testWidgets('shows progress at once and ignores a second tap', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.gate = Completer<void>();
      await tester.tap(find.byIcon(Icons.my_location));
      await tester.pump();
      expect(find.text('Getting your location...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(find.byType(CircularProgressIndicator));
      await tester.pump();
      _location.gate!.complete();
      await _settle(tester);
      expect(_location.fixCalls, 1);
      expect(_location.permissionAsked, 1);
    });

    testWidgets('denied: the sheet explains, can retry and can go manual', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.allowed = false;
      await tapLocate(tester);
      expect(find.text('Allow Location Access'), findsOneWidget);
      expect(
        find.text('Allow location access to find nearby workers.'),
        findsOneWidget,
      );
      expect(find.text('Open App Settings'), findsNothing);
      expect(_state.searchArea, isNull);

      _location.allowed = true;
      await tester.tap(find.text('Allow Location'));
      await _settle(tester);
      expect(find.text('Allow Location Access'), findsNothing);
      expect(_state.searchArea?.latitude, 28.61);
    });

    testWidgets('denied: Choose Location Manually opens the area sheet', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.allowed = false;
      await tapLocate(tester);
      await tester.tap(find.text('Choose Location Manually'));
      await _settle(tester);
      expect(find.text('Which area?'), findsOneWidget);
    });

    testWidgets('dismissing the sheet leaves a notice to try again', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.allowed = false;
      await tapLocate(tester);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      expect(find.text('Allow Location Access'), findsNothing);
      expect(
        find.text('Allow location access to find nearby workers.'),
        findsOneWidget,
      );
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('permanently denied offers app settings, not a prompt', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.blocked = true;
      await tapLocate(tester);
      expect(find.text('Allow Location'), findsNothing);
      expect(find.text('Try Again'), findsNothing);
      await tester.tap(find.text('Open App Settings'));
      await tester.pump();
      expect(_location.opened, ['app']);
      expect(_location.permissionAsked, 1);
    });

    testWidgets('returning from app settings re-checks without a prompt', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.blocked = true;
      await tapLocate(tester);
      await tester.tap(find.text('Open App Settings'));
      await tester.pump();

      _location.blocked = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);
      expect(find.text('Allow Location Access'), findsNothing);
      expect(_state.searchArea?.latitude, 28.61);
    });

    testWidgets('location off: the sheet turns it on with the system dialog', (
      tester,
    ) async {
      final dir = _Directory([_w(1, skill: Skill.electrician)]);
      await _open(tester, directory: dir, withArea: false);
      await _select(tester, ['Electrician']);
      _location.serviceOn = false;
      _location.enable = EnableResult.enabled;
      await tapLocate(tester);
      expect(find.text('Turn On Location'), findsNWidgets(2));
      expect(
        find.text('Enable location to find workers near you.'),
        findsOneWidget,
      );
      expect(_location.permissionAsked, 0);

      await tester.tap(find.widgetWithText(FilledButton, 'Turn On Location'));
      await tester.pumpAndSettle();
      expect(_location.enableCalls, 1);
      expect(_location.opened, isEmpty);
      expect(_state.searchArea?.latitude, 28.61);
      expect(dir.queries.single.skills, [Skill.electrician]);
    });

    testWidgets('location off: declining the dialog keeps the sheet', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.serviceOn = false;
      _location.enable = EnableResult.declined;
      await tapLocate(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Turn On Location'));
      await _settle(tester);

      expect(find.text('Location is switched off on your phone.'), findsOne);
      expect(_state.searchArea, isNull);
      expect(_location.opened, isEmpty);
      expect(find.text('Choose Location Manually'), findsOneWidget);
    });

    testWidgets('location off: without a system dialog it opens settings', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.serviceOn = false;
      await tapLocate(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Turn On Location'));
      await _settle(tester);
      expect(_location.opened, ['location']);

      _location.serviceOn = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);
      expect(_state.searchArea?.latitude, 28.61);
    });

    testWidgets('a reading that fails after turning on can be retried', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.serviceOn = false;
      _location.enable = EnableResult.enabled;
      _location.fixError = TimeoutException('slow');
      await tapLocate(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Turn On Location'));
      await _settle(tester);
      expect(find.text('Location Not Found'), findsOneWidget);

      _location.fixError = null;
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(find.text('Location Not Found'), findsNothing);
      expect(_state.searchArea?.latitude, 28.61);
      expect(_location.fixCalls, 2);
    });

    testWidgets('a timeout or failed reading can be retried', (tester) async {
      await _open(tester, withArea: false);
      _location.fixError = TimeoutException('slow');
      await tapLocate(tester);
      expect(
        find.text('Could not find your location. Please try again.'),
        findsOneWidget,
      );

      _location.fixError = null;
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(_state.searchArea?.latitude, 28.61);
      expect(_location.fixCalls, 2);
    });

    testWidgets('a poor reading warns, is used, and is not searched alone', (
      tester,
    ) async {
      final dir = _Directory([_w(1, skill: Skill.electrician)]);
      await _open(tester, directory: dir, withArea: false);
      await _select(tester, ['Electrician']);
      _location.accuracy = 900;
      await tapLocate(tester);
      await tester.pumpAndSettle();

      expect(find.text('Your location may not be accurate.'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
      expect(find.text('Choose Location Manually'), findsOneWidget);
      expect(_state.searchArea?.latitude, 28.61);
      expect(dir.queries, isEmpty);
      expect(_findButton, findsOneWidget);
    });

    testWidgets('an impossible reading is rejected', (tester) async {
      await _open(tester, withArea: false);
      _location.fixError = StateError('bad');
      await tapLocate(tester);
      expect(_state.searchArea, isNull);
      expect(
        find.text('Could not find your location. Please try again.'),
        findsOneWidget,
      );
    });

    testWidgets('choosing manually cancels a locate still in progress', (
      tester,
    ) async {
      await _open(tester, withArea: false);
      _location.gate = Completer<void>();
      await tester.tap(find.byIcon(Icons.my_location));
      await tester.pump();
      await tester.tap(find.text('Getting your location...'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'Ring Road');
      await tester.pump();
      await tester.tap(find.text('Show workers'));
      await tester.pumpAndSettle();

      _location.gate!.complete();
      await _settle(tester);
      expect(_state.searchArea, const SearchArea.named('Ring Road'));
    });
  });

  group('searching', () {
    testWidgets('shows the search while the backend works, then results', (
      tester,
    ) async {
      final dir = _Directory([_w(1, skill: Skill.electrician, name: 'Ramesh')])
        ..gate = Completer<void>();
      await _open(tester, directory: dir);
      await _select(tester, ['Electrician', 'Plumber']);
      await tester.tap(_findButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Finding Workers Near You'), findsOneWidget);
      expect(find.text('Searching for available workers...'), findsOneWidget);
      expect(find.text('Within 5 km of Sector 12'), findsOneWidget);
      expect(find.text('Cancel Search'), findsOneWidget);
      expect(find.text('Electrician'), findsWidgets);
      expect(find.text('Plumber'), findsWidgets);
      expect(find.text('Ramesh'), findsNothing);
      expect(dir.queries.single.skillIds, ['electrician', 'plumber']);
      expect(dir.queries.single.radiusKm, 5);

      dir.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Workers Found'), findsOneWidget);
      expect(find.text('Ramesh'), findsOneWidget);
      expect(find.text('Searching for available workers...'), findsNothing);
    });

    testWidgets('the search can be cancelled and started again', (
      tester,
    ) async {
      final dir = _Directory([_w(1, skill: Skill.electrician)])
        ..gate = Completer<void>();
      await _open(tester, directory: dir);
      await _select(tester, ['Electrician']);
      await tester.tap(_findButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Cancel Search'));
      await tester.pumpAndSettle();
      expect(find.text('Search cancelled.'), findsOneWidget);

      // The late answer of the cancelled search changes nothing.
      dir.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Search cancelled.'), findsOneWidget);
      expect(find.text('Worker 1'), findsNothing);

      await tester.tap(find.text('Search Again'));
      await tester.pumpAndSettle();
      expect(find.text('Worker 1'), findsOneWidget);
      expect(dir.queries, hasLength(2));
    });

    testWidgets('leaving the screen mid-search is safe', (tester) async {
      final dir = _Directory([_w(1)])..gate = Completer<void>();
      await _open(tester, directory: dir);
      await _select(tester, ['Mason']);
      await tester.tap(_findButton);
      await tester.pump();
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      dir.gate!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _toTop(tester);
      expect(find.text('What work do you need?'), findsOneWidget);
    });

    testWidgets('no workers offers a larger area, one step at a time', (
      tester,
    ) async {
      final dir = _Directory([]);
      await _open(tester, directory: dir);
      await _search(tester, ['Electrician']);

      expect(find.text('No available workers found nearby.'), findsOneWidget);
      expect(find.text('Searched within 5 km.'), findsOneWidget);
      expect(find.text('Change Skills'), findsOneWidget);

      await tester.tap(find.text('Search Larger Area (10 km)'));
      await tester.pumpAndSettle();
      expect(dir.queries.last.radiusKm, 10);
      expect(find.text('Searched within 10 km.'), findsOneWidget);

      await tester.tap(find.text('Search Larger Area (20 km)'));
      await tester.pumpAndSettle();
      expect(dir.queries.last.radiusKm, 20);
      expect(find.textContaining('Search Larger Area'), findsNothing);
      expect(dir.queries.map((q) => q.radiusKm), [5, 10, 20]);
    });

    testWidgets('Change Skills returns with the selection kept', (
      tester,
    ) async {
      await _open(tester, directory: _Directory([]));
      await _search(tester, ['Electrician', 'Plumber']);
      await tester.tap(find.text('Change Skills'));
      await tester.pumpAndSettle();
      await _toTop(tester);
      expect(find.text('2 Skills Selected'), findsOneWidget);
    });

    testWidgets('a failure can be retried', (tester) async {
      final dir = _Directory([_w(1)])..fail = true;
      await _open(tester, directory: dir);
      await _search(tester, ['Mason']);
      expect(find.text('Unable to search right now.'), findsOneWidget);

      dir.fail = false;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Worker 1'), findsOneWidget);
    });

    testWidgets('a search that never answers ends in a failure', (
      tester,
    ) async {
      final dir = _Directory([_w(1)])..never = true;
      await _open(tester, directory: dir);
      await _select(tester, ['Mason']);
      await tester.tap(_findButton);
      await tester.pump();
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(find.text('Unable to search right now.'), findsOneWidget);
    });

    testWidgets('the map shows the radius and only server-given cells', (
      tester,
    ) async {
      final map = _FakeMap();
      final dir = _Directory([
        _w(1),
        AvailableWorker(
          id: 2,
          name: 'Worker 2',
          skill: Skill.mason,
          distanceKm: 2,
          approximatePosition: (latitude: 28.62, longitude: 77.21),
        ),
      ]);
      await _open(
        tester,
        directory: dir,
        withArea: false,
        permitted: true,
        startup: true,
      );
      searchMapProvider = map;
      await _search(tester, ['Mason']);

      expect(find.byKey(const ValueKey('fake_map')), findsOneWidget);
      final last = map.seen.last;
      expect(last.radiusKm, 5);
      expect(last.centerLatitude, 28.61);
      expect(last.markers, [(id: 2, latitude: 28.62, longitude: 77.21)]);
      expect(last.pulsing, isFalse);
      expect(map.seen.any((d) => d.pulsing), isTrue);
    });
  });

  group('results', () {
    testWidgets('cards show only the matching skills, each worker once', (
      tester,
    ) async {
      final dir = _Directory([
        _w(
          1,
          skill: Skill.electrician,
          other: [Skill.plumber],
          name: 'Ramesh',
          km: 0.5,
        ),
        _w(
          2,
          skill: Skill.plumber,
          other: [Skill.mason],
          name: 'Suresh',
          km: 2.5,
        ),
      ]);
      await _open(tester, directory: dir);
      await _search(tester, ['Electrician', 'Plumber']);

      expect(find.text('Ramesh'), findsOneWidget);
      expect(find.text('Electrician • Plumber'), findsOneWidget);
      expect(find.text('Suresh'), findsOneWidget);
      expect(find.text('Plumber'), findsWidgets);
      expect(find.text('Mason'), findsNothing);
      expect(find.text('Under 1 km'), findsOneWidget);
      expect(find.text('About 2.5 km'), findsOneWidget);
      expect(find.text('Available'), findsNWidgets(2));
      expect(find.text('View Details'), findsNWidgets(2));
      expect(find.text('Contact'), findsNothing);
      expect(find.textContaining('+91 9'), findsNothing);
      expect(find.textContaining('₹'), findsNothing);
    });

    testWidgets('a marker opens a short card, then the details', (
      tester,
    ) async {
      final map = _FakeMap();
      final dir = _Directory([
        AvailableWorker(
          id: 2,
          name: 'Ramesh',
          skill: Skill.mason,
          distanceKm: 2,
          approximatePosition: (latitude: 28.62, longitude: 77.21),
        ),
      ]);
      await _open(tester, directory: dir);
      searchMapProvider = map;
      await _search(tester, ['Mason']);

      expect(map.seen.last.interactive, isTrue);
      expect(map.seen.last.selectedMarkerId, isNull);
      map.seen.last.onMarkerTap!(2);
      await tester.pumpAndSettle();
      expect(map.seen.last.selectedMarkerId, 2);
      expect(find.text('Ramesh'), findsNWidgets(2));
      expect(find.byTooltip('Close'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Ramesh'), findsOneWidget);
      expect(find.byTooltip('Close'), findsNothing);

      await _openDetails(tester, 'Ramesh');
      expect(find.text('Worker Details'), findsOneWidget);
      expect(find.textContaining('+91 9'), findsNothing);
    });

    testWidgets('the results sheet has collapsed, half and full stops', (
      tester,
    ) async {
      await _open(tester, directory: _Directory([_w(1), _w(2), _w(3)]));
      await _search(tester, ['Mason']);
      double top() => tester.getTopLeft(find.text('Workers Found')).dy;
      final half = top();

      await tester.drag(find.text('Workers Found'), const Offset(0, 900));
      await tester.pumpAndSettle();
      final collapsed = top();
      expect(collapsed, greaterThan(half));

      await tester.drag(find.text('Workers Found'), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(top(), lessThan(half));
    });

    testWidgets('cards read well to screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      final dir = _Directory([
        _w(
          1,
          skill: Skill.electrician,
          other: [Skill.plumber],
          name: 'Ramesh',
          km: 0.5,
        ),
      ]);
      await _open(tester, directory: dir);
      await _search(tester, ['Electrician', 'Plumber']);

      expect(find.bySemanticsLabel('View Details, Ramesh'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Ramesh, Electrician • Plumber, Under 1 km, Available',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('loads more pages while scrolling', (tester) async {
      final dir = _Directory([for (var i = 1; i <= 25; i++) _w(i)]);
      await _open(tester, directory: dir);
      await _search(tester, ['Mason']);
      expect(find.text('Worker 1'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Worker 25'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Worker 25'), findsOneWidget);
      expect(dir.cursors, containsAll([null, '10', '20']));
    });

    testWidgets('availability is checked again when the app returns', (
      tester,
    ) async {
      final dir = _Directory([_w(1), _w(2)]);
      await _open(tester, directory: dir);
      await _search(tester, ['Mason']);
      expect(find.text('Worker 2'), findsOneWidget);

      dir.workers = [_w(1)];
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Worker 1'), findsOneWidget);
      expect(find.text('Worker 2'), findsNothing);
    });

    testWidgets('large text does not overflow', (tester) async {
      final dir = _Directory([_w(1), _w(2)]);
      await _open(tester, directory: dir, textScale: 2);
      await _search(tester, ['Mason']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('uses the selected language', (tester) async {
      await _open(
        tester,
        directory: _Directory([]),
        language: AppLanguage.hindi,
      );
      await _search(tester, [
        Skill.mason.label(AppLanguage.hindi),
      ], button: find.widgetWithText(FilledButton, 'मज़दूर खोजें'));
      expect(find.text('पास में कोई उपलब्ध मज़दूर नहीं मिला।'), findsOneWidget);
    });
  });

  group('contact', () {
    testWidgets('details offer Contact only, no request action', (
      tester,
    ) async {
      await _open(tester);
      await _search(tester, ['Mason']);
      await _openDetails(tester, 'Mohan Lal');

      expect(_contact, findsOneWidget);
      expect(find.text('Request Worker'), findsNothing);
      expect(find.textContaining('+91 9'), findsNothing);
    });

    testWidgets('without a subscription Contact opens the plans', (
      tester,
    ) async {
      await _open(tester);
      await _search(tester, ['Mason']);
      await _openDetails(tester, 'Mohan Lal');
      await _tapVisible(tester, _contact);

      expect(find.text('Choose Your Plan'), findsWidgets);
      expect(find.text('Call Now'), findsNothing);
      expect(find.textContaining('+91 9'), findsNothing);
      expect(_dialer.dialed, isEmpty);
    });

    testWidgets('a subscriber sees the number and dials only on Call Now', (
      tester,
    ) async {
      await _open(tester);
      (_state.subscriptionApi as DemoSubscriptionApi).grant(
        DemoSubscriptionApi.demoPlans.first,
      );
      await _search(tester, ['Mason']);
      expect(_dialer.dialed, isEmpty);

      await _openDetails(tester, 'Mohan Lal');
      expect(_dialer.dialed, isEmpty);
      await _tapVisible(tester, _contact);

      expect(find.text('Worker contact'), findsOneWidget);
      expect(find.text('Mobile number'), findsOneWidget);
      expect(find.text('+91 90000 00001'), findsOneWidget);
      expect(_dialer.dialed, isEmpty);

      await tester.tap(find.text('Call Now'));
      await tester.pumpAndSettle();
      expect(_dialer.dialed, ['+919000000001']);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('+91 90000 00001'), findsNothing);
      expect(_dialer.dialed, hasLength(1));
    });

    testWidgets(
      'buying a plan returns to the same worker and shows the number',
      (tester) async {
        await _open(tester);
        await _search(tester, ['Mason']);
        await _openDetails(tester, 'Mohan Lal');
        await _tapVisible(tester, _contact);
        expect(find.text('Choose Your Plan'), findsWidgets);

        await tester.tap(find.text('Subscribe').first);
        await tester.pumpAndSettle();

        expect(find.text('Choose Your Plan'), findsNothing);
        expect(find.text('Mohan Lal'), findsWidgets);
        expect(find.text('Worker contact'), findsOneWidget);
        expect(find.text('+91 90000 00001'), findsOneWidget);
        expect(_dialer.dialed, isEmpty);
      },
    );

    testWidgets('a worker who has not agreed is not contacted', (tester) async {
      await _open(tester);
      (_state.subscriptionApi as DemoSubscriptionApi).grant(
        DemoSubscriptionApi.demoPlans.first,
      );
      await _search(tester, ['Helper']);

      await _openDetails(tester, 'Salim Khan');
      await _tapVisible(tester, _contact);
      expect(
        find.text('This worker has not allowed contact yet.'),
        findsOneWidget,
      );
      expect(_dialer.dialed, isEmpty);
      expect(find.textContaining('+91 9'), findsNothing);
    });

    testWidgets('a failure is reported and Contact works again', (
      tester,
    ) async {
      await _open(tester, access: _FailingAccess());
      await _search(tester, ['Mason']);
      await _openDetails(tester, 'Mohan Lal');
      await _tapVisible(tester, _contact);

      expect(
        find.text('Could not get contact details. Try again.'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(_contact).onPressed, isNotNull);
      expect(_dialer.dialed, isEmpty);
    });
  });
}
