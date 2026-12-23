import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../location_activation.dart';
import '../../location_gate.dart';
import '../../models.dart';
import '../../search_map.dart';
import '../../search_map_tiles.dart';
import '../../skill_widgets.dart';
import '../../theme.dart';
import '../../worker_directory.dart';
import 'area_flow.dart';
import 'worker_search_screen.dart';

/// Find Workers: a map to place the search, a sheet of skills to pick from,
/// and one button. Nothing else.
class BusinessHomePage extends StatefulWidget {
  const BusinessHomePage({super.key});

  @override
  State<BusinessHomePage> createState() => _BusinessHomePageState();
}

class _BusinessHomePageState extends State<BusinessHomePage>
    with WidgetsBindingObserver {
  // Selection order is kept; only the tiles and the bar listen to it.
  final _selected = ValueNotifier<List<Skill>>(const []);
  static const _peek = 0.30;

  // True once the user has dragged the map, so the label stops saying "near me".
  bool _pinned = false;

  final _sheet = DraggableScrollableController();
  bool _locating = false;
  LocationIssue? _issue;
  bool _poor = false;
  bool _awaitingSettings = false;

  // Latest reading, kept in memory for the map only; never saved or logged.
  DeviceFix? _here;

  // Bumped by every new locate or manual choice, so a late answer is ignored.
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final app = AppScope.read(context);
    app.loadCategories();
    // Offered once after sign-in, and only when no place is chosen yet.
    if (app.searchArea == null && !app.locationOffered) {
      app.locationOffered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _locateMe();
      });
    }
  }

  // Resolves the locality after the map has already moved.
  Future<void> _nameArea(
    AppState app,
    SearchArea area,
    DeviceFix fix,
    int gen,
  ) async {
    final name = await locationAccess.placeName(fix.latitude, fix.longitude);
    if (!mounted || gen != _gen || name == null) return;
    if (app.searchArea == area) {
      app.setSearchArea(
        SearchArea.near(fix.latitude, fix.longitude, label: name),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from Settings re-checks once, without opening any prompt.
    if (state == AppLifecycleState.resumed && _awaitingSettings) {
      _awaitingSettings = false;
      _locateMe();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sheet.dispose();
    _selected.dispose();
    super.dispose();
  }

  void _toggle(Skill skill) {
    final list = _selected.value;
    _selected.value = list.contains(skill)
        ? [
            for (final s in list)
              if (s != skill) s,
          ]
        : [...list, skill];
  }

  void _clearLocate() {
    _gen++;
    _locating = false;
    _issue = null;
    _poor = false;
  }

  Future<void> _changeArea() async {
    final app = AppScope.read(context);
    final area = await showAreaSheet(context);
    if (area == null || !mounted) return;
    setState(() {
      _clearLocate();
      _pinned = false;
    });
    app.setSearchArea(area);
  }

  // Uses a permission already given without prompting, asks at most once
  // otherwise, and opens the location sheet when the user has to act.
  Future<void> _locateMe() async {
    if (_locating) return;
    final gen = ++_gen;
    setState(() {
      _locating = true;
      _issue = null;
      _poor = false;
    });
    var outcome = await detectLocation(askPermission: false);
    if (mounted && gen == _gen && outcome.issue == LocationIssue.denied) {
      outcome = await detectLocation();
    }
    if (!mounted || gen != _gen) return;
    final issue = outcome.issue;
    if (issue == null) {
      await _useLocation(outcome, gen);
      return;
    }
    // A failed reading is shown inline; anything the user must act on gets
    // the sheet, with the inline notice left behind if it is dismissed.
    final inline =
        issue == LocationIssue.timeout || issue == LocationIssue.unavailable;
    setState(() {
      _locating = false;
      _issue = inline ? issue : null;
    });
    if (inline) return;
    final result = await showLocationSheet(context, issue: issue);
    if (!mounted || gen != _gen) return;
    if (result == null) {
      setState(() => _issue = issue);
      return;
    }
    if (result.manual) {
      await _changeArea();
    } else {
      await _useLocation(result.outcome!, gen);
    }
  }

  Future<void> _useLocation(LocationOutcome outcome, int gen) async {
    final app = AppScope.read(context);
    final area = outcome.area!;
    final fix = outcome.fix!;
    setState(() {
      _locating = false;
      _issue = null;
      _poor = outcome.poorAccuracy;
      _pinned = false;
      _here = fix;
    });
    app.setSearchArea(area);
    _nameArea(app, area, fix, gen);
    // An uncertain reading is shown with a warning, never searched silently.
    if (_poor) return;
    await _searchAfterLocate();
  }

  Future<void> _searchAfterLocate() async {
    if (_selected.value.isNotEmpty) {
      await _find();
    } else if (_sheet.isAttached && _sheet.size < 0.5) {
      await _sheet.animateTo(
        0.5,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _openSettings() async {
    if (_issue == LocationIssue.serviceOff) {
      final answer = await locationAccess.requestEnableService();
      if (!mounted) return;
      if (answer == EnableResult.enabled) {
        await _locateMe();
        return;
      }
      if (answer == EnableResult.declined) return;
      _awaitingSettings = true;
      await locationAccess.openLocationSettings();
    } else {
      _awaitingSettings = true;
      await locationAccess.openAppSettings();
    }
  }

  void _pinMoved(double latitude, double longitude) {
    setState(() {
      _clearLocate();
      _pinned = true;
    });
    AppScope.read(context).setSearchArea(SearchArea.near(latitude, longitude));
  }

  Future<void> _find() async {
    final skills = _selected.value;
    if (skills.isEmpty) return;
    final app = AppScope.read(context);
    var area = app.searchArea;
    if (area == null) {
      area = await showAreaSheet(context);
      if (area == null || !mounted) return;
      app.setSearchArea(area);
    }
    if (!mounted) return;
    final chosen = area;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkerSearchScreen(skills: skills, area: chosen),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final area = app.searchArea;
    final place = _locating
        ? context.tr('loc_getting')
        : area == null
        ? context.tr('select_location')
        : area.name ??
              area.label ??
              context.tr(_pinned ? 'pinned_location' : 'near_me');
    final here = _here;
    final showHere = here != null && (_pinned || area?.name != null);
    final within = context
        .tr('within_km')
        .replaceAll('{n}', '5')
        .replaceAll('{place}', place);
    return Scaffold(
      backgroundColor: Colors.white,
      body: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: box.maxHeight * _peek,
              child: searchMapProvider.build(
                context,
                SearchMapData(
                  radiusKm: 5,
                  label: within,
                  centerLatitude: area?.latitude,
                  centerLongitude: area?.longitude,
                  interactive: true,
                  onCenterChanged: _pinMoved,
                  userLatitude: showHere ? here.latitude : null,
                  userLongitude: showHere ? here.longitude : null,
                  userAccuracyMeters: showHere ? here.accuracyMeters : null,
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(kSpaceM),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _LocationSelector(
                              place: place,
                              onTap: _changeArea,
                            ),
                          ),
                          const SizedBox(width: kSpaceS),
                          _LocateButton(onTap: _locateMe, busy: _locating),
                        ],
                      ),
                      if (_issue != null || _poor)
                        Padding(
                          padding: const EdgeInsets.only(top: kSpaceS),
                          child: _LocationNotice(
                            issue: _issue,
                            onRetry: _locateMe,
                            onManual: _changeArea,
                            onSettings: _openSettings,
                          ),
                        )
                      else if (area != null &&
                          searchMapProvider is TileMapProvider)
                        Padding(
                          padding: const EdgeInsets.only(top: kSpaceS),
                          child: _Hint(text: context.tr('map_pin_hint')),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            DraggableScrollableSheet(
              controller: _sheet,
              initialChildSize: 0.5,
              minChildSize: _peek,
              maxChildSize: 0.92,
              snap: true,
              snapSizes: const [_peek, 0.5, 0.92],
              builder: (context, controller) => _SkillSheet(
                controller: controller,
                selected: _selected,
                onToggle: _toggle,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _FindBar(selected: _selected, onFind: _find),
    );
  }
}

class _SkillSheet extends StatelessWidget {
  const _SkillSheet({
    required this.controller,
    required this.selected,
    required this.onToggle,
  });

  final ScrollController controller;
  final ValueNotifier<List<Skill>> selected;
  final ValueChanged<Skill> onToggle;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusL)),
        boxShadow: [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 16,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: CustomScrollView(
        controller: controller,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.symmetric(vertical: kSpaceS),
                    decoration: BoxDecoration(
                      color: kBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    kSpaceM,
                    kSpaceS,
                    kSpaceM,
                    kSpaceM,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _SkillsHeader(selected: selected),
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(kSpaceM, 0, kSpaceM, kSpaceM),
            sliver: SliverSkillGrid(
              columns: 2,
              itemCount: app.categories.length,
              itemBuilder: (context, i) {
                final skill = app.categories[i];
                return ValueListenableBuilder<List<Skill>>(
                  valueListenable: selected,
                  builder: (context, list, _) => SkillCard(
                    skill: skill,
                    label: skill.label(app.language),
                    selected: list.contains(skill),
                    onTap: () => onToggle(skill),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LocateButton extends StatelessWidget {
  const _LocateButton({required this.onTap, this.busy = false});

  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.tr('locate_me'),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusM),
          side: const BorderSide(color: kBorder, width: 1.5),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kRadiusM),
          ),
          onTap: busy ? null : onTap,
          child: SizedBox(
            width: 64,
            height: 64,
            child: busy
                ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: context.accent,
                    ),
                  )
                : Icon(Icons.my_location, size: 28, color: context.accent),
          ),
        ),
      ),
    );
  }
}

/// Why the location could not be used, with the ways forward. Never blocks
/// the map or the skill list.
class _LocationNotice extends StatelessWidget {
  const _LocationNotice({
    required this.issue,
    required this.onRetry,
    required this.onManual,
    required this.onSettings,
  });

  /// Null means the reading worked but is not very accurate.
  final LocationIssue? issue;
  final VoidCallback onRetry;
  final VoidCallback onManual;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final key = switch (issue) {
      null => 'loc_inaccurate',
      LocationIssue.denied => 'loc_denied',
      LocationIssue.deniedForever => 'loc_denied_forever',
      LocationIssue.serviceOff => 'loc_off',
      LocationIssue.timeout || LocationIssue.unavailable => 'loc_failed',
    };
    final needsSettings =
        issue == LocationIssue.deniedForever ||
        issue == LocationIssue.serviceOff;
    // Asking again cannot help while the permission is blocked.
    final canRetry = issue != LocationIssue.deniedForever;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: Colors.white,
        elevation: 3,
        borderRadius: BorderRadius.circular(kRadiusM),
        child: Padding(
          padding: const EdgeInsets.all(kSpaceM),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr(key),
                style: const TextStyle(fontSize: 16, color: kText),
              ),
              const SizedBox(height: kSpaceS),
              Wrap(
                spacing: kSpaceS,
                runSpacing: kSpaceS,
                children: [
                  if (needsSettings)
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: context.accent,
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: onSettings,
                      child: Text(
                        context.tr(
                          issue == LocationIssue.serviceOff
                              ? 'loc_turn_on'
                              : 'loc_open_app_settings',
                        ),
                      ),
                    ),
                  if (canRetry)
                    (needsSettings ? OutlinedButton.new : FilledButton.new)(
                      style: needsSettings
                          ? OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                            )
                          : FilledButton.styleFrom(
                              backgroundColor: context.accent,
                              minimumSize: const Size(0, 48),
                            ),
                      onPressed: onRetry,
                      child: Text(context.tr('loc_try_again')),
                    ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: onManual,
                    child: Text(context.tr('loc_manual')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xE6FFFFFF),
        borderRadius: BorderRadius.circular(32),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kSpaceM, vertical: 6),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: kText),
        ),
      ),
    );
  }
}

class _LocationSelector extends StatelessWidget {
  const _LocationSelector({required this.place, required this.onTap});

  final String place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = context.tr('search_location');
    return Semantics(
      button: true,
      label: '$label, $place',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusM),
          side: const BorderSide(color: kBorder, width: 1.5),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kRadiusM),
          ),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kSpaceM,
                vertical: kSpaceS,
              ),
              child: Row(
                children: [
                  Icon(Icons.place, size: 28, color: context.accent),
                  const SizedBox(width: kSpaceM),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(fontSize: 13, color: kMuted),
                        ),
                        Text(
                          place,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: kText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: kMuted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SkillsHeader extends StatelessWidget {
  const _SkillsHeader({required this.selected});

  final ValueNotifier<List<Skill>> selected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('search_hint'),
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: kText,
          ),
        ),
        const SizedBox(height: 4),
        ValueListenableBuilder<List<Skill>>(
          valueListenable: selected,
          builder: (context, list, _) {
            final n = list.length;
            final text = n == 0
                ? context.tr('select_many_hint')
                : n == 1
                ? context.tr('skills_selected_one')
                : context.tr('skills_selected').replaceAll('{n}', '$n');
            return Semantics(
              liveRegion: true,
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: n == 0 ? FontWeight.w400 : FontWeight.w700,
                  color: n == 0 ? kMuted : context.accent,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _FindBar extends StatelessWidget {
  const _FindBar({required this.selected, required this.onFind});

  final ValueNotifier<List<Skill>> selected;
  final VoidCallback onFind;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: kBorder)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(kSpaceM),
        child: ValueListenableBuilder<List<Skill>>(
          valueListenable: selected,
          builder: (context, list, _) => FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.accent,
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: list.isEmpty ? null : onFind,
            child: Text(
              context.tr('find_workers'),
              style: const TextStyle(fontSize: 18),
            ),
          ),
        ),
      ),
    );
  }
}
