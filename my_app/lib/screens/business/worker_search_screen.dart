import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../profile_widgets.dart';
import '../../search_map.dart';
import '../../theme.dart';
import '../../widgets.dart';
import '../../worker_directory.dart';
import '../../worker_search.dart';
import 'worker_card.dart';
import 'worker_detail_screen.dart';

/// Runs one real search for the chosen skills and shows each stage of it:
/// preparing, searching on a map, results, nothing found, failure, cancelled.
class WorkerSearchScreen extends StatefulWidget {
  const WorkerSearchScreen({
    super.key,
    required this.skills,
    required this.area,
  });

  final List<Skill> skills;
  final SearchArea area;

  @override
  State<WorkerSearchScreen> createState() => _WorkerSearchScreenState();
}

class _WorkerSearchScreenState extends State<WorkerSearchScreen>
    with WidgetsBindingObserver {
  late final WorkerSearch _search = WorkerSearch(
    directory: AppScope.read(context).workerDirectory,
    skills: widget.skills,
    area: widget.area,
  );
  SearchPhase? _handled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _search.addListener(_onChanged);
    // The first frame shows "preparing"; the request starts right after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _search.start();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  // Availability can change while the app is away, so ask again on return.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _search.refresh();
  }

  void _onChanged() {
    final error = _search.error;
    if (_search.phase == SearchPhase.failed && _handled != SearchPhase.failed) {
      _handled = SearchPhase.failed;
      if (error is AccountApiException &&
          error.error == AccountError.sessionExpired) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) handleAccountError(context, error);
        });
      }
    } else if (_search.phase != SearchPhase.failed) {
      _handled = null;
    }
  }

  void _changeSkills() => Navigator.of(context).pop();

  void _openDetails(AvailableWorker worker) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            WorkerDetailScreen(worker: worker, wanted: widget.skills),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: topBar(context, context.tr('finding_title')),
      body: ListenableBuilder(
        listenable: _search,
        builder: (context, _) {
          final phase = _search.phase;
          final Widget view;
          switch (phase) {
            case SearchPhase.preparing:
            case SearchPhase.searching:
              view = _MapWithPanel(
                key: const ValueKey('loading'),
                search: _search,
                area: widget.area,
                searching: true,
                panel: _SearchingPanel(
                  status: context.tr(
                    phase == SearchPhase.preparing
                        ? 'status_preparing'
                        : 'status_searching',
                  ),
                  skills: widget.skills,
                  onCancel: _search.cancel,
                ),
              );
            case SearchPhase.found:
              view = _Results(
                key: const ValueKey('found'),
                search: _search,
                area: widget.area,
                onViewDetails: _openDetails,
              );
            case SearchPhase.empty:
              final larger = _search.largerRadiusKm;
              view = _MapWithPanel(
                key: const ValueKey('empty'),
                search: _search,
                area: widget.area,
                panel: _MessagePanel(
                  icon: Icons.person_search_outlined,
                  title: context.tr('no_workers_found'),
                  note: context
                      .tr('searched_within')
                      .replaceAll('{n}', '${_search.radiusKm}'),
                  primary: larger == null
                      ? null
                      : context
                            .tr('search_larger')
                            .replaceAll('{n}', '$larger'),
                  onPrimary: _search.searchLarger,
                  secondary: context.tr('change_skills'),
                  onSecondary: _changeSkills,
                ),
              );
            case SearchPhase.failed:
              view = _MapWithPanel(
                key: const ValueKey('failed'),
                search: _search,
                area: widget.area,
                panel: _MessagePanel(
                  icon: Icons.cloud_off_outlined,
                  title: context.tr('search_failed'),
                  primary: context.tr('search_retry'),
                  onPrimary: _search.start,
                  secondary: context.tr('change_skills'),
                  onSecondary: _changeSkills,
                ),
              );
            case SearchPhase.cancelled:
              view = _MapWithPanel(
                key: const ValueKey('cancelled'),
                search: _search,
                area: widget.area,
                panel: _MessagePanel(
                  icon: Icons.cancel_outlined,
                  title: context.tr('search_cancelled'),
                  primary: context.tr('search_again'),
                  onPrimary: _search.start,
                  secondary: context.tr('change_skills'),
                  onSecondary: _changeSkills,
                ),
              );
          }
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: view,
          );
        },
      ),
    );
  }
}

/// The map for the current search, with the radius named on top of it.
class _SearchMap extends StatelessWidget {
  const _SearchMap({
    required this.search,
    required this.area,
    this.searching = false,
    this.selectedId,
    this.onMarkerTap,
  });

  final WorkerSearch search;
  final SearchArea area;
  final bool searching;
  final int? selectedId;
  final ValueChanged<int>? onMarkerTap;

  @override
  Widget build(BuildContext context) {
    final place = area.name ?? area.label ?? context.tr('near_me');
    final within = context
        .tr('within_km')
        .replaceAll('{n}', '${search.radiusKm}')
        .replaceAll('{place}', place);
    final markers = <MapMarker>[
      for (final w in search.items)
        if (w.approximatePosition case final p?)
          (id: w.id, latitude: p.latitude, longitude: p.longitude),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        searchMapProvider.build(
          context,
          SearchMapData(
            radiusKm: search.radiusKm,
            label: within,
            centerLatitude: area.latitude,
            centerLongitude: area.longitude,
            markers: markers,
            pulsing: searching,
            selectedMarkerId: selectedId,
            onMarkerTap: onMarkerTap,
            interactive: onMarkerTap != null,
          ),
        ),
        Positioned(
          top: kSpaceM,
          left: kSpaceM,
          right: kSpaceM,
          child: Align(
            alignment: Alignment.topCenter,
            child: _Pill(text: within),
          ),
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: kSpaceM, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: kBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: kText,
        ),
      ),
    );
  }
}

/// Map above, a status panel below. The panel scrolls if text is very large.
class _MapWithPanel extends StatelessWidget {
  const _MapWithPanel({
    super.key,
    required this.search,
    required this.area,
    required this.panel,
    this.searching = false,
  });

  final WorkerSearch search;
  final SearchArea area;
  final Widget panel;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Column(
      children: [
        Expanded(
          child: _SearchMap(search: search, area: area, searching: searching),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * 0.6),
          child: _PanelSurface(child: SingleChildScrollView(child: panel)),
        ),
      ],
    );
  }
}

class _PanelSurface extends StatelessWidget {
  const _PanelSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: kBorder)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: kSpaceM),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            kSpaceL,
            kSpaceL,
            kSpaceL,
            kSpaceS,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _SkillChips extends StatelessWidget {
  const _SkillChips({required this.skills, this.center = true});

  final List<Skill> skills;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final language = context.app.language;
    return Wrap(
      alignment: center ? WrapAlignment.center : WrapAlignment.start,
      spacing: kSpaceS,
      runSpacing: kSpaceS,
      children: [
        for (final s in skills)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: kBlueLight,
              borderRadius: BorderRadius.circular(32),
            ),
            child: Text(
              s.label(language),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.accent,
              ),
            ),
          ),
      ],
    );
  }
}

class _SearchingPanel extends StatelessWidget {
  const _SearchingPanel({
    required this.status,
    required this.skills,
    required this.onCancel,
  });

  final String status;
  final List<Skill> skills;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            status,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: kText,
            ),
          ),
        ),
        const SizedBox(height: kSpaceM),
        _SkillChips(skills: skills),
        const SizedBox(height: kSpaceL),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
          ),
          onPressed: onCancel,
          child: Text(
            context.tr('cancel_search'),
            style: const TextStyle(fontSize: 16),
          ),
        ),
      ],
    );
  }
}

class _MessagePanel extends StatelessWidget {
  const _MessagePanel({
    required this.icon,
    required this.title,
    required this.onSecondary,
    required this.secondary,
    this.note,
    this.primary,
    this.onPrimary,
  });

  final IconData icon;
  final String title;
  final String? note;
  final String? primary;
  final VoidCallback? onPrimary;
  final String secondary;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(icon, size: 40, color: kMuted),
        const SizedBox(height: kSpaceS),
        Semantics(
          liveRegion: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: kText,
            ),
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 4),
          Text(
            note!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: kMuted),
          ),
        ],
        const SizedBox(height: kSpaceL),
        if (primary != null) ...[
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.accent,
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: onPrimary,
            child: Text(primary!, style: const TextStyle(fontSize: 16)),
          ),
          const SizedBox(height: kSpaceS),
        ],
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
          ),
          onPressed: onSecondary,
          child: Text(secondary, style: const TextStyle(fontSize: 16)),
        ),
      ],
    );
  }
}

/// Map behind a draggable sheet with collapsed, half and expanded stops. The
/// map only takes gestures above the sheet's collapsed height, so the two
/// never compete for a drag.
class _Results extends StatefulWidget {
  const _Results({
    super.key,
    required this.search,
    required this.area,
    required this.onViewDetails,
  });

  final WorkerSearch search;
  final SearchArea area;
  final ValueChanged<AvailableWorker> onViewDetails;

  @override
  State<_Results> createState() => _ResultsState();
}

class _ResultsState extends State<_Results> {
  static const _collapsed = 0.16;
  int? _selectedId;

  AvailableWorker? get _selected {
    for (final w in widget.search.items) {
      if (w.id == _selectedId) return w;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: constraints.maxHeight * _collapsed,
            child: _SearchMap(
              search: widget.search,
              area: widget.area,
              selectedId: _selectedId,
              onMarkerTap: (id) => setState(() => _selectedId = id),
            ),
          ),
          DraggableScrollableSheet(
            initialChildSize: 0.5,
            minChildSize: _collapsed,
            maxChildSize: 0.92,
            snap: true,
            snapSizes: const [_collapsed, 0.5, 0.92],
            builder: (context, controller) => _ResultsSheet(
              controller: controller,
              search: widget.search,
              onViewDetails: widget.onViewDetails,
            ),
          ),
          Positioned(
            top: 64,
            left: kSpaceM,
            right: kSpaceM,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: selected == null
                  ? const SizedBox.shrink()
                  : _MarkerCard(
                      key: ValueKey(selected.id),
                      worker: selected,
                      wanted: widget.search.skills,
                      onOpen: () => widget.onViewDetails(selected),
                      onClose: () => setState(() => _selectedId = null),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The short card for a tapped map marker: no exact place, just enough to
/// decide whether to open the full details.
class _MarkerCard extends StatelessWidget {
  const _MarkerCard({
    super.key,
    required this.worker,
    required this.wanted,
    required this.onOpen,
    required this.onClose,
  });

  final AvailableWorker worker;
  final List<Skill> wanted;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final matched = worker.matching(wanted);
    final language = context.app.language;
    final skill = (matched.isEmpty ? [worker.skill] : matched)
        .map((s) => s.label(language))
        .join(' • ');
    final distance = approximateDistance(context, worker.distanceKm);
    return Material(
      color: Colors.white,
      elevation: 4,
      borderRadius: BorderRadius.circular(kRadiusM),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label:
                  '${worker.name}, $skill, $distance, '
                  '${context.tr('view_details')}',
              excludeSemantics: true,
              onTap: onOpen,
              child: InkWell(
                borderRadius: BorderRadius.circular(kRadiusM),
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.all(kSpaceM),
                  child: Row(
                    children: [
                      ProfileAvatar(imageUrl: worker.avatarUrl, size: 44),
                      const SizedBox(width: kSpaceM),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              worker.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: kText,
                              ),
                            ),
                            Text(
                              '$skill • $distance',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                color: kMuted,
                              ),
                            ),
                            Text(
                              context.tr('available'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: kGreenDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: context.tr('close'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

class _ResultsSheet extends StatelessWidget {
  const _ResultsSheet({
    required this.controller,
    required this.search,
    required this.onViewDetails,
  });

  final ScrollController controller;
  final WorkerSearch search;
  final ValueChanged<AvailableWorker> onViewDetails;

  @override
  Widget build(BuildContext context) {
    final items = search.items;
    final footer = search.loadingMore || search.moreError != null;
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
              crossAxisAlignment: CrossAxisAlignment.start,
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          context.tr('workers_found'),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: kText,
                          ),
                        ),
                      ),
                      const SizedBox(height: kSpaceS),
                      _SkillChips(skills: search.skills, center: false),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              kSpaceM,
              0,
              kSpaceM,
              kSpaceM + MediaQuery.viewPaddingOf(context).bottom,
            ),
            sliver: SliverList.builder(
              itemCount: items.length + (footer ? 1 : 0),
              itemBuilder: (context, i) {
                if (i >= items.length) return _ListFooter(search: search);
                if (search.hasMore && i >= items.length - 3) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => search.loadMore(),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: kSpaceM),
                  child: WorkerCard(
                    key: ValueKey(items[i].id),
                    worker: items[i],
                    wanted: search.skills,
                    onViewDetails: () => onViewDetails(items[i]),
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

class _ListFooter extends StatelessWidget {
  const _ListFooter({required this.search});

  final WorkerSearch search;

  @override
  Widget build(BuildContext context) {
    if (search.moreError != null) {
      return Center(
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(160, 52)),
          onPressed: search.retryMore,
          child: Text(
            context.tr('search_retry'),
            style: const TextStyle(fontSize: 16),
          ),
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: kSpaceM),
      child: Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      ),
    );
  }
}
