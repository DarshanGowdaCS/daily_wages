import 'dart:async';

import 'package:my_app/job_request.dart';
import 'package:my_app/models.dart';
import 'package:my_app/worker_directory.dart';

JobRequest jobRequest({
  String id = 'r1',
  int workerId = 7,
  Skill skill = Skill.plumber,
  RequestStatus status = RequestStatus.pending,
  Duration? expiresIn,
  String? businessName = 'Sharma Builders',
  String? areaName = 'Sector 12',
  String? details,
}) => JobRequest(
  id: id,
  workerId: workerId,
  skill: skill,
  status: status,
  businessName: businessName,
  areaName: areaName,
  details: details,
  expiresIn: expiresIn,
);

/// A scriptable backend: nothing happens unless a test makes it happen.
class FakeRequestApi implements RequestApi {
  // Business side.
  JobRequest? createResult;
  Object? createError;
  Completer<void>? createGate;
  final createKeys = <String>[];
  final createdFor = <({int workerId, Skill skill})>[];
  JobRequest? getResult;
  Object? getError;
  int gets = 0;
  JobRequest? cancelResult;
  Object? cancelError;
  int cancels = 0;
  final watchers = <StreamController<JobRequest>>[];

  // Worker side.
  List<JobRequest> incomingList = [];
  Object? incomingError;
  int incomingCalls = 0;
  JobRequest? respondResult;
  Object? respondError;
  Completer<void>? respondGate;
  final responses = <({String id, bool accept})>[];
  final incomingWatchers = <StreamController<JobRequest>>[];

  int get creates => createKeys.length;
  StreamController<JobRequest> get lastWatcher => watchers.last;

  @override
  Future<JobRequest> create({
    required int workerId,
    required Skill skill,
    required SearchArea area,
    required String idempotencyKey,
  }) async {
    createKeys.add(idempotencyKey);
    createdFor.add((workerId: workerId, skill: skill));
    await createGate?.future;
    if (createError != null) throw createError!;
    return createResult ?? jobRequest(workerId: workerId, skill: skill);
  }

  @override
  Future<JobRequest> get(String id) async {
    gets++;
    if (getError != null) throw getError!;
    return getResult ?? jobRequest(id: id);
  }

  @override
  Future<JobRequest> cancel(String id) async {
    cancels++;
    if (cancelError != null) throw cancelError!;
    return cancelResult ?? jobRequest(id: id, status: RequestStatus.cancelled);
  }

  @override
  Future<List<JobRequest>> incoming() async {
    incomingCalls++;
    if (incomingError != null) throw incomingError!;
    return List.of(incomingList);
  }

  @override
  Future<JobRequest> respond(String id, {required bool accept}) async {
    responses.add((id: id, accept: accept));
    await respondGate?.future;
    if (respondError != null) throw respondError!;
    return respondResult ??
        jobRequest(
          id: id,
          status: accept ? RequestStatus.accepted : RequestStatus.declined,
        );
  }

  @override
  Stream<JobRequest> watch(String id) {
    final c = StreamController<JobRequest>();
    watchers.add(c);
    return c.stream;
  }

  @override
  Stream<JobRequest> watchIncoming() {
    final c = StreamController<JobRequest>();
    incomingWatchers.add(c);
    return c.stream;
  }
}
