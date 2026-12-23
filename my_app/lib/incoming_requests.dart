import 'dart:async';

import 'package:flutter/foundation.dart';

import 'account_api.dart';
import 'job_request.dart';

/// What happened when the worker answered a request.
enum RespondOutcome { accepted, declined, gone, failed, sessionExpired }

/// The worker's open requests. Loaded once, then kept current over the live
/// connection; it only runs while [start] has been called (the worker is
/// available and the screen is showing), so nothing polls in the background.
class IncomingRequests extends ChangeNotifier {
  IncomingRequests(
    this.api, {
    this.reconnectDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 3),
      Duration(seconds: 8),
    ],
    this.expiryGrace = const Duration(seconds: 2),
  });

  final RequestApi api;
  final List<Duration> reconnectDelays;
  final Duration expiryGrace;

  final _items = <String, JobRequest>{};
  final _expiresAt = <String, DateTime>{};
  final _busy = <String>{};
  bool _active = false;
  bool _loading = false;
  bool _loaded = false;
  bool _disposed = false;
  AccountError? _error;
  StreamSubscription<JobRequest>? _sub;
  Timer? _retry;
  Timer? _expiry;
  int _attempt = 0;
  int _generation = 0;

  /// Open requests, oldest first as the server sent them.
  List<JobRequest> get items => List.unmodifiable(_items.values);
  bool get loading => _loading;

  /// True once the first answer from the server (even an empty one) arrived.
  bool get loaded => _loaded;
  bool get active => _active;

  /// Why the requests could not be loaded or followed, if they could not.
  AccountError? get error => _error;
  bool isBusy(String id) => _busy.contains(id);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Starts loading and following requests. Safe to call again.
  void start() {
    if (_active || _disposed) return;
    _active = true;
    _attempt = 0;
    _begin();
  }

  /// Stops following and forgets the list; nothing stays on screen or open
  /// while the worker is unavailable.
  void stop() {
    _generation++;
    _active = false;
    _halt();
    _items.clear();
    _expiresAt.clear();
    _busy.clear();
    _loaded = false;
    _loading = false;
    _error = null;
    _notify();
  }

  /// Loads again, for the Retry button or when the app returns.
  void reload() {
    if (!_active) return;
    _halt();
    _attempt = 0;
    _begin();
  }

  void _halt() {
    _sub?.cancel();
    _sub = null;
    _retry?.cancel();
    _retry = null;
    _expiry?.cancel();
    _expiry = null;
  }

  Future<void> _begin() async {
    final generation = ++_generation;
    _loading = true;
    _error = null;
    _notify();
    try {
      final list = await api.incoming();
      if (generation != _generation) return;
      _replace(list);
      _loaded = true;
      _loading = false;
      _error = null;
      _notify();
      _arm();
      _watch(generation);
    } on AccountApiException catch (e) {
      if (generation != _generation) return;
      _loading = false;
      _error = e.error;
      _notify();
      if (e.error == AccountError.network) _reconnect(generation);
    }
  }

  void _replace(List<JobRequest> list) {
    _items.clear();
    _expiresAt.clear();
    for (final r in list) {
      _upsert(r);
    }
  }

  void _upsert(JobRequest r) {
    if (r.status != RequestStatus.pending) {
      _items.remove(r.id);
      _expiresAt.remove(r.id);
      return;
    }
    _items[r.id] = r;
    final left = r.expiresIn;
    if (left != null) _expiresAt[r.id] = DateTime.now().add(left);
  }

  void _watch(int generation) {
    _sub = api.watchIncoming().listen(
      (r) {
        if (generation != _generation) return;
        _attempt = 0;
        _upsert(r);
        _notify();
        _arm();
      },
      onError: (Object e) => _dropped(generation, e),
      onDone: () => _dropped(generation, null),
    );
  }

  void _dropped(int generation, Object? e) {
    if (generation != _generation || _sub == null) return;
    _sub?.cancel();
    _sub = null;
    if (e is AccountApiException && e.error == AccountError.sessionExpired) {
      _error = AccountError.sessionExpired;
      _notify();
      return;
    }
    _reconnect(generation);
  }

  void _reconnect(int generation) {
    if (_attempt >= reconnectDelays.length) {
      _error = AccountError.network;
      _notify();
      return;
    }
    _retry = Timer(reconnectDelays[_attempt++], () {
      _retry = null;
      if (generation == _generation && _active) _refreshThenWatch(generation);
    });
  }

  // A reload first, so anything missed while disconnected is picked up.
  Future<void> _refreshThenWatch(int generation) async {
    try {
      final list = await api.incoming();
      if (generation != _generation) return;
      _replace(list);
      _loaded = true;
      _error = null;
      _notify();
      _arm();
      _watch(generation);
    } on AccountApiException catch (e) {
      if (generation != _generation) return;
      if (e.error == AccountError.network) {
        _reconnect(generation);
      } else {
        _error = e.error;
        _notify();
      }
    }
  }

  // One timer for the soonest expiry; the server decides what is expired.
  void _arm() {
    _expiry?.cancel();
    _expiry = null;
    if (_expiresAt.isEmpty || !_active) return;
    final soonest = _expiresAt.values.reduce((a, b) => a.isBefore(b) ? a : b);
    var wait = soonest.difference(DateTime.now()) + expiryGrace;
    if (wait.isNegative) wait = expiryGrace;
    final generation = _generation;
    _expiry = Timer(wait, () {
      _expiry = null;
      if (generation != _generation || !_active) return;
      _halt();
      _begin();
    });
  }

  /// Sends the worker's answer. Nothing is accepted automatically: this only
  /// runs from the Accept or Decline button.
  Future<RespondOutcome> respond(String id, {required bool accept}) async {
    if (_busy.contains(id) || !_items.containsKey(id)) {
      return RespondOutcome.failed;
    }
    _busy.add(id);
    _notify();
    try {
      final result = await api.respond(id, accept: accept);
      final expected = accept ? RequestStatus.accepted : RequestStatus.declined;
      _remove(id);
      if (result.status == expected) {
        return accept ? RespondOutcome.accepted : RespondOutcome.declined;
      }
      return RespondOutcome.gone;
    } on AccountApiException catch (e) {
      if (e.error == AccountError.gone) {
        _remove(id);
        return RespondOutcome.gone;
      }
      _busy.remove(id);
      _notify();
      return e.error == AccountError.sessionExpired
          ? RespondOutcome.sessionExpired
          : RespondOutcome.failed;
    }
  }

  void _remove(String id) {
    _items.remove(id);
    _expiresAt.remove(id);
    _busy.remove(id);
    _notify();
    _arm();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _halt();
    super.dispose();
  }
}
