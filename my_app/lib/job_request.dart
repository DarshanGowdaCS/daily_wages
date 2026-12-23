import 'account_api.dart';
import 'models.dart';
import 'worker_directory.dart';

/// Server-confirmed state of a worker request. Only the backend moves a
/// request out of [pending].
enum RequestStatus {
  pending,
  accepted,
  declined,
  expired,
  cancelled;

  bool get isFinal => this != pending;

  /// Null for anything the app does not know, so it is never shown as success.
  static RequestStatus? parse(Object? wire) {
    if (wire is! String) return null;
    for (final s in values) {
      if (s.name == wire.toLowerCase()) return s;
    }
    return null;
  }
}

/// One request from a business to one worker for one skill.
class JobRequest {
  const JobRequest({
    required this.id,
    required this.workerId,
    required this.skill,
    required this.status,
    this.businessName,
    this.areaName,
    this.details,
    this.expiresIn,
  });

  final String id;
  final int workerId;
  final Skill skill;
  final RequestStatus status;

  /// Taken from the business account by the server; shown to the worker.
  final String? businessName;

  /// Approximate place of the work, never an exact address.
  final String? areaName;
  final String? details;

  /// Time left to answer when the server sent it; null once final.
  final Duration? expiresIn;
}

/// Worker-request calls the backend must provide. Failures are thrown as
/// [AccountApiException] (network, sessionExpired, rateLimited, unavailable,
/// gone, failed).
///
/// The server must:
///  * authenticate every call and authorise it: a business may only create,
///    read and cancel its own requests; a worker may only read and answer
///    requests addressed to them;
///  * create a request only for a worker who is available, listed and eligible
///    for the skill, and return one request per [idempotencyKey]; a second
///    pending request from the same business to the same worker returns the
///    existing one instead of creating another;
///  * rate-limit creation per business and per worker, and block abusive
///    accounts;
///  * move a request out of pending exactly once (accept, decline, cancel or
///    expiry), reject later changes with `gone`, and expire it after a fixed
///    time, reporting the time left in [JobRequest.expiresIn];
///  * show the worker only the business name, the skill, the approximate area
///    and optional job details, never the business phone number;
///  * push every status change to the business on [watch] and every new or
///    changed request to the worker on [watchIncoming], and also send a
///    mobile push notification while the app is closed;
///  * write an audit record of each create and status change, and delete
///    finished requests after the retention period.
abstract class RequestApi {
  /// `POST /requests` with header `Idempotency-Key`.
  Future<JobRequest> create({
    required int workerId,
    required Skill skill,
    required SearchArea area,
    required String idempotencyKey,
  });

  /// `GET /requests/{id}`.
  Future<JobRequest> get(String id);

  /// `POST /requests/{id}/cancel`; returns the request as the server now has it.
  Future<JobRequest> cancel(String id);

  /// `GET /requests/incoming`: the worker's open requests.
  Future<List<JobRequest>> incoming();

  /// `POST /requests/{id}/accept` or `/decline`.
  Future<JobRequest> respond(String id, {required bool accept});

  /// `GET /requests/{id}/events`: server-sent events with the request's new
  /// state. Ends when the request is final or the connection drops.
  Stream<JobRequest> watch(String id);

  /// `GET /requests/incoming/events`: the worker's open requests as they
  /// arrive or change.
  Stream<JobRequest> watchIncoming();
}

/// Default until the backend is connected: every call reports unavailable, so
/// no request is ever pretended to be sent or answered.
class UnavailableRequestApi implements RequestApi {
  const UnavailableRequestApi();

  static const _error = AccountApiException(AccountError.unavailable);

  @override
  Future<JobRequest> create({
    required int workerId,
    required Skill skill,
    required SearchArea area,
    required String idempotencyKey,
  }) => Future.error(_error);

  @override
  Future<JobRequest> get(String id) => Future.error(_error);

  @override
  Future<JobRequest> cancel(String id) => Future.error(_error);

  @override
  Future<List<JobRequest>> incoming() => Future.error(_error);

  @override
  Future<JobRequest> respond(String id, {required bool accept}) =>
      Future.error(_error);

  @override
  Stream<JobRequest> watch(String id) => Stream.error(_error);

  @override
  Stream<JobRequest> watchIncoming() => Stream.error(_error);
}
