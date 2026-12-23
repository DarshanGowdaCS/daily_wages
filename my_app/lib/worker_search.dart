import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'worker_directory.dart';

enum SearchPhase { preparing, searching, found, empty, failed, cancelled }

/// One real backend search for workers with any of [skills] near [area], and
/// its paginated results. Every state change comes from the directory's
/// answer, the user, or the [timeout]; nothing is simulated.
class WorkerSearch extends ChangeNotifier {
  WorkerSearch({
    required this.directory,
    required this.skills,
    required this.area,
    this.radiusKm = 5,
    this.pageSize = 10,
    this.timeout = const Duration(seconds: 20),
  });

  final WorkerDirectory directory;
  final List<Skill> skills;
  final SearchArea area;
  final int pageSize;

  /// A search never waits longer than this, so loading is never endless.
  final Duration timeout;

  int radiusKm;
  SearchPhase _phase = SearchPhase.preparing;
  List<AvailableWorker> _items = const [];
  String? _cursor;
  Object? _error;
  Object? _moreError;
  bool _loadingMore = false;
  int _generation = 0;
  bool _disposed = false;

  SearchPhase get phase => _phase;
  List<AvailableWorker> get items => _items;
  bool get hasMore => _cursor != null;
  bool get loadingMore => _loadingMore;

  /// Why the search failed (phase [SearchPhase.failed]).
  Object? get error => _error;

  /// Why the next page failed; the loaded workers stay usable.
  Object? get moreError => _moreError;

  /// The next larger radius to offer, or null at the largest.
  int? get largerRadiusKm {
    for (final r in kSearchRadiiKm) {
      if (r > radiusKm) return r;
    }
    return null;
  }

  WorkerQuery get _query =>
      WorkerQuery(area: area, skills: skills, radiusKm: radiusKm);

  /// Runs the search from the first page.
  Future<void> start() => _run(silent: false);

  /// Searches a wider area; call only after the user chose it.
  Future<void> searchLarger() {
    final next = largerRadiusKm;
    if (next != null) radiusKm = next;
    return start();
  }

  /// Asks again without clearing the list, so availability changes appear
  /// without a loading flash. A failure keeps what is already shown.
  Future<void> refresh() {
    if (_phase != SearchPhase.found && _phase != SearchPhase.empty) {
      return Future.value();
    }
    return _run(silent: true);
  }

  void cancel() {
    if (_phase == SearchPhase.found ||
        _phase == SearchPhase.empty ||
        _phase == SearchPhase.cancelled) {
      return;
    }
    _generation++;
    _phase = SearchPhase.cancelled;
    _notify();
  }

  Future<void> _run({required bool silent}) async {
    final generation = ++_generation;
    if (!silent) {
      _phase = SearchPhase.preparing;
      _items = const [];
      _cursor = null;
      _error = null;
      _moreError = null;
      _loadingMore = false;
      if (skills.isEmpty) {
        _phase = SearchPhase.empty;
        _notify();
        return;
      }
      _phase = SearchPhase.searching;
      _notify();
    }
    try {
      final page = await directory
          .searchWorkers(_query, pageSize: pageSize)
          .timeout(timeout);
      if (generation != _generation) return;
      _items = _visible(page.workers);
      _cursor = page.nextCursor;
      _moreError = null;
      _loadingMore = false;
      _phase = _items.isEmpty && _cursor == null
          ? SearchPhase.empty
          : SearchPhase.found;
    } on Object catch (e) {
      if (generation != _generation || silent) return;
      _error = e;
      _phase = SearchPhase.failed;
    }
    _notify();
  }

  /// Fetches the next page; safe to call often.
  Future<void> loadMore() async {
    final cursor = _cursor;
    if (_phase != SearchPhase.found ||
        cursor == null ||
        _loadingMore ||
        _moreError != null) {
      return;
    }
    final generation = _generation;
    _loadingMore = true;
    _notify();
    try {
      final page = await directory
          .searchWorkers(_query, cursor: cursor, pageSize: pageSize)
          .timeout(timeout);
      if (generation != _generation) return;
      final known = {for (final w in _items) w.id};
      _items = [
        ..._items,
        for (final w in _visible(page.workers))
          if (known.add(w.id)) w,
      ];
      _cursor = page.nextCursor;
    } on Object catch (e) {
      if (generation != _generation) return;
      _moreError = e;
    }
    _loadingMore = false;
    _notify();
  }

  /// Retries a failed next page.
  Future<void> retryMore() {
    _moreError = null;
    return loadMore();
  }

  // The server lists only available workers; hide any stale entry anyway.
  List<AvailableWorker> _visible(List<AvailableWorker> workers) => [
    for (final w in workers)
      if (w.availableToday) w,
  ];

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
