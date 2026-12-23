import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'account_api.dart';
import 'job_request.dart';
import 'models.dart';
import 'worker_directory.dart';

/// What the business sees for one worker. Accepted, declined, expired and
/// cancelled are only ever set from a status the server sent.
enum RequestPhase {
  idle,
  requesting,
  waiting,
  accepted,
  declined,
  expired,
  cancelled,
  failed,
}

String newIdempotencyKey() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// The request from this business to one worker: sending, waiting for the
/// answer over the live connection, and the final result.
class RequestFlow extends ChangeNotifier {
  RequestFlow({
    required this.api,
    required this.worker,
    this.reconnectDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 3),
      Duration(seconds: 8),
    ],
    this.expiryGrace = const Duration(seconds: 3),
    String Function()? newKey,
  }) : _newKey = newKey ?? newIdempotencyKey;

  final RequestApi api;
  final AvailableWorker worker;

  /// Waits before each reconnect of the live connection; when they run out
  /// the result is reported as unconfirmed instead of waiting forever.
  final List<Duration> reconnectDelays;

  /// Extra time after the server's expiry before the app asks once more.
  final Duration expiryGrace;
  final String Function() _newKey;

  RequestPhase _phase = RequestPhase.idle;
  JobRequest? _request;
  AccountError? _error;
  AccountError? _cancelError;
  Skill? _skill;
  bool _cancelling = false;
  bool _disposed = false;

  /// Set by the details screen while it is showing this request, so the
  /// in-app notification is not repeated.
  bool visible = false;

  String? _key;
  Skill? _keySkill;
  StreamSubscription<JobRequest>? _sub;
  Timer? _retry;
  Timer? _deadline;
  int _attempt = 0;

  RequestPhase get phase => _phase;
  JobRequest? get request => _request;
  Skill? get skill => _request?.skill ?? _skill;

  /// Why sending failed, or why a sent request could not be confirmed.
  AccountError? get error => _error;

  /// Why the last cancel did not go through.
  AccountError? get cancelError => _cancelError;
  bool get cancelling => _cancelling;

  /// A request was sent, but its answer could not be checked.
  bool get unconfirmed => _phase == RequestPhase.failed && _request != null;

  bool get canSend =>
      _phase == RequestPhase.idle ||
      _phase == RequestPhase.declined ||
      _phase == RequestPhase.expired ||
      _phase == RequestPhase.cancelled ||
      (_phase == RequestPhase.failed && _request == null);

  void _set(RequestPhase phase, {AccountError? error}) {
    _phase = phase;
    _error = error;
    if (!_disposed) notifyListeners();
  }

  /// Sends the request. Ignored while one is already in flight or accepted,
  /// so a double tap can never create two.
  Future<void> send(Skill skill, SearchArea area) async {
    if (!canSend) return;
    _skill = skill;
    _request = null;
    _cancelError = null;
    if (_keySkill != skill) _key = null;
    final key = _key ??= _newKey();
    _keySkill = skill;
    _set(RequestPhase.requesting);
    try {
      final request = await api.create(
        workerId: worker.id,
        skill: skill,
        area: area,
        idempotencyKey: key,
      );
      if (_disposed) return;
      _key = null;
      _attempt = 0;
      _apply(request);
    } on AccountApiException catch (e) {
      if (_disposed) return;
      // Only a lost reply may have created the request, so only then is the
      // same key reused: the server answers with the one it already made.
      if (e.error != AccountError.network) _key = null;
      _set(RequestPhase.failed, error: e.error);
    }
  }

  void _apply(JobRequest request) {
    if (_disposed) return;
    if (_request != null && request.id != _request!.id) return;
    _request = request;
    _cancelling = false;
    switch (request.status) {
      case RequestStatus.pending:
        final wasWaiting = _phase == RequestPhase.waiting;
        _set(RequestPhase.waiting);
        if (_sub == null && _retry == null) _watch();
        if (!wasWaiting || _deadline == null) _armDeadline(request.expiresIn);
      case RequestStatus.accepted:
        _finish(RequestPhase.accepted);
      case RequestStatus.declined:
        _finish(RequestPhase.declined);
      case RequestStatus.expired:
        _finish(RequestPhase.expired);
      case RequestStatus.cancelled:
        _finish(RequestPhase.cancelled);
    }
  }

  void _finish(RequestPhase phase) {
    _stop();
    _set(phase);
  }

  void _stop() {
    _sub?.cancel();
    _sub = null;
    _retry?.cancel();
    _retry = null;
    _deadline?.cancel();
    _deadline = null;
  }

  void _watch() {
    final id = _request?.id;
    if (id == null) return;
    _sub = api
        .watch(id)
        .listen(
          (update) {
            _attempt = 0;
            _apply(update);
          },
          onError: _dropped,
          onDone: () => _dropped(null),
        );
  }

  void _dropped(Object? error) {
    if (_sub == null || _disposed) return;
    _sub?.cancel();
    _sub = null;
    if (error is AccountApiException &&
        error.error == AccountError.sessionExpired) {
      _stop();
      _set(RequestPhase.failed, error: AccountError.sessionExpired);
      return;
    }
    if (_phase != RequestPhase.waiting) return;
    if (_attempt >= reconnectDelays.length) {
      _stop();
      _set(RequestPhase.failed, error: AccountError.network);
      return;
    }
    _retry = Timer(reconnectDelays[_attempt++], () async {
      _retry = null;
      await _poll();
      if (_phase == RequestPhase.waiting && _sub == null) _watch();
    });
  }

  Future<void> _poll() async {
    final id = _request?.id;
    if (id == null) return;
    try {
      final latest = await api.get(id);
      _apply(latest);
    } on AccountApiException catch (e) {
      if (_disposed) return;
      if (e.error == AccountError.sessionExpired) {
        _stop();
        _set(RequestPhase.failed, error: e.error);
      }
    }
  }

  void _armDeadline(Duration? left) {
    _deadline?.cancel();
    _deadline = null;
    if (left == null) return;
    _deadline = Timer(left + expiryGrace, () async {
      _deadline = null;
      await _poll();
      if (_phase == RequestPhase.waiting) {
        _stop();
        _set(RequestPhase.failed, error: AccountError.failed);
      }
    });
  }

  /// Asks the server to cancel. What it answers is shown, which can be
  /// "accepted" when the worker answered first.
  Future<void> cancel() async {
    final id = _request?.id;
    if (_phase != RequestPhase.waiting || id == null || _cancelling) return;
    _cancelling = true;
    _cancelError = null;
    notifyListeners();
    try {
      _apply(await api.cancel(id));
    } on AccountApiException catch (e) {
      if (_disposed) return;
      _cancelling = false;
      if (e.error == AccountError.gone) {
        await _poll();
      } else {
        _cancelError = e.error;
      }
      if (!_disposed) notifyListeners();
    }
  }

  /// Checks the server again, for example after the app returns to the
  /// foreground or the user taps "Check Again".
  Future<void> refresh() async {
    final open = _phase == RequestPhase.waiting || unconfirmed;
    if (_request == null || !open) return;
    _stop();
    _attempt = 0;
    _set(RequestPhase.waiting);
    await _poll();
    if (_phase == RequestPhase.waiting && _sub == null) _watch();
    if (_phase == RequestPhase.waiting && _deadline == null) {
      _armDeadline(_request?.expiresIn);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}

/// A change the business should hear about even when the details screen is
/// closed.
class RequestUpdate {
  const RequestUpdate({
    required this.worker,
    required this.phase,
    required this.skill,
  });

  final AvailableWorker worker;
  final RequestPhase phase;
  final Skill skill;
}

/// Keeps one [RequestFlow] per worker so a pending request keeps being
/// followed after the details screen is closed.
class RequestCenter {
  RequestCenter(this.api);

  final RequestApi api;
  final _flows = <int, RequestFlow>{};
  final _last = <int, RequestPhase>{};
  final _updates = StreamController<RequestUpdate>.broadcast();

  /// Answers and failures to show as an in-app notice.
  Stream<RequestUpdate> get updates => _updates.stream;

  RequestFlow flowFor(AvailableWorker worker) {
    return _flows.putIfAbsent(worker.id, () {
      final flow = RequestFlow(api: api, worker: worker);
      _last[worker.id] = flow.phase;
      flow.addListener(() => _changed(flow));
      return flow;
    });
  }

  void _changed(RequestFlow flow) {
    final id = flow.worker.id;
    final before = _last[id];
    final now = flow.phase;
    _last[id] = now;
    if (before == now || flow.visible || _updates.isClosed) return;
    final notable = switch (now) {
      RequestPhase.accepted ||
      RequestPhase.declined ||
      RequestPhase.expired => true,
      RequestPhase.failed => flow.unconfirmed,
      _ => false,
    };
    final skill = flow.skill;
    if (notable && skill != null) {
      _updates.add(
        RequestUpdate(worker: flow.worker, phase: now, skill: skill),
      );
    }
  }

  void refreshAll() {
    for (final flow in _flows.values) {
      if (flow.phase == RequestPhase.waiting || flow.unconfirmed) {
        flow.refresh();
      }
    }
  }

  /// Drops every request, for example on sign out.
  void clear() {
    for (final flow in _flows.values) {
      flow.dispose();
    }
    _flows.clear();
    _last.clear();
  }
}
