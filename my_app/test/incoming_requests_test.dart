import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/account_api.dart';
import 'package:my_app/incoming_requests.dart';
import 'package:my_app/job_request.dart';

import 'fake_request_api.dart';

Future<void> _tick([int ms = 40]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

AccountApiException _err(AccountError e) => AccountApiException(e);

void main() {
  late FakeRequestApi api;
  late IncomingRequests incoming;

  IncomingRequests make() => IncomingRequests(
    api,
    reconnectDelays: const [
      Duration(milliseconds: 10),
      Duration(milliseconds: 10),
    ],
    expiryGrace: const Duration(milliseconds: 10),
  );

  setUp(() {
    api = FakeRequestApi();
    incoming = make();
  });

  tearDown(() => incoming.dispose());

  test('loads nothing and opens nothing until started', () async {
    await _tick();
    expect(api.incomingCalls, 0);
    expect(api.incomingWatchers, isEmpty);
    expect(incoming.items, isEmpty);
  });

  test('start loads the open requests then follows new ones', () async {
    api.incomingList = [jobRequest(id: 'a', details: 'Fix a tap')];
    incoming.start();
    await _tick();
    expect(incoming.loaded, isTrue);
    expect(incoming.items.map((r) => r.id), ['a']);
    expect(api.incomingWatchers, hasLength(1));

    api.incomingWatchers.single.add(jobRequest(id: 'b'));
    await _tick();
    expect(incoming.items.map((r) => r.id), ['a', 'b']);
  });

  test('starting twice opens one connection', () async {
    incoming
      ..start()
      ..start();
    await _tick();
    expect(api.incomingCalls, 1);
    expect(api.incomingWatchers, hasLength(1));
  });

  test('a request the business cancelled disappears', () async {
    api.incomingList = [jobRequest(id: 'a')];
    incoming.start();
    await _tick();
    api.incomingWatchers.single.add(
      jobRequest(id: 'a', status: RequestStatus.cancelled),
    );
    await _tick();
    expect(incoming.items, isEmpty);
  });

  test('stop closes the connection and clears the list', () async {
    api.incomingList = [jobRequest(id: 'a')];
    incoming.start();
    await _tick();
    incoming.stop();
    expect(incoming.items, isEmpty);
    expect(incoming.active, isFalse);
    expect(api.incomingWatchers.single.hasListener, isFalse);
  });

  test('a failed first load reports the error and offers reload', () async {
    api.incomingError = _err(AccountError.unavailable);
    incoming.start();
    await _tick();
    expect(incoming.error, AccountError.unavailable);
    expect(incoming.loaded, isFalse);
    api.incomingError = null;
    api.incomingList = [jobRequest(id: 'a')];
    incoming.reload();
    await _tick();
    expect(incoming.error, isNull);
    expect(incoming.items, hasLength(1));
  });

  test('a network failure is retried a few times, then reported', () async {
    api.incomingError = _err(AccountError.network);
    incoming.start();
    await _tick(200);
    expect(api.incomingCalls, 3);
    expect(incoming.error, AccountError.network);
  });

  test('a dropped connection reloads, so nothing is missed', () async {
    incoming.start();
    await _tick();
    api.incomingList = [jobRequest(id: 'late')];
    await api.incomingWatchers.single.close();
    await _tick(100);
    expect(incoming.items.map((r) => r.id), ['late']);
    expect(api.incomingWatchers, hasLength(2));
  });

  test('an expired login is reported without retrying', () async {
    incoming.start();
    await _tick();
    api.incomingWatchers.single.addError(_err(AccountError.sessionExpired));
    await _tick();
    expect(incoming.error, AccountError.sessionExpired);
    expect(api.incomingCalls, 1);
  });

  test('accept updates the server once and removes the card', () async {
    api.incomingList = [jobRequest(id: 'a'), jobRequest(id: 'b')];
    incoming.start();
    await _tick();
    final outcome = await incoming.respond('a', accept: true);
    expect(outcome, RespondOutcome.accepted);
    expect(api.responses, [(id: 'a', accept: true)]);
    expect(incoming.items.map((r) => r.id), ['b']);
  });

  test('decline sends decline', () async {
    api.incomingList = [jobRequest(id: 'a')];
    incoming.start();
    await _tick();
    expect(await incoming.respond('a', accept: false), RespondOutcome.declined);
    expect(api.responses.single.accept, isFalse);
  });

  test('a double tap sends one answer', () async {
    api.incomingList = [jobRequest(id: 'a')];
    api.respondGate = Completer<void>();
    incoming.start();
    await _tick();
    final first = incoming.respond('a', accept: true);
    final second = await incoming.respond('a', accept: true);
    expect(second, RespondOutcome.failed);
    expect(incoming.isBusy('a'), isTrue);
    api.respondGate!.complete();
    await first;
    expect(api.responses, hasLength(1));
  });

  test('a request already withdrawn is removed with a gone result', () async {
    api.incomingList = [jobRequest(id: 'a')];
    api.respondError = _err(AccountError.gone);
    incoming.start();
    await _tick();
    expect(await incoming.respond('a', accept: true), RespondOutcome.gone);
    expect(incoming.items, isEmpty);
  });

  test('a failed answer keeps the card so it can be tried again', () async {
    api.incomingList = [jobRequest(id: 'a')];
    api.respondError = _err(AccountError.network);
    incoming.start();
    await _tick();
    expect(await incoming.respond('a', accept: true), RespondOutcome.failed);
    expect(incoming.items, hasLength(1));
    expect(incoming.isBusy('a'), isFalse);
    api.respondError = null;
    expect(await incoming.respond('a', accept: true), RespondOutcome.accepted);
  });

  test(
    'an answer the server turned into expired is not shown as accepted',
    () async {
      api.incomingList = [jobRequest(id: 'a')];
      api.respondResult = jobRequest(id: 'a', status: RequestStatus.expired);
      incoming.start();
      await _tick();
      expect(await incoming.respond('a', accept: true), RespondOutcome.gone);
      expect(incoming.items, isEmpty);
    },
  );

  test('reloads once at the soonest expiry', () async {
    api.incomingList = [
      jobRequest(id: 'a', expiresIn: const Duration(milliseconds: 250)),
    ];
    incoming.start();
    await _tick();
    api.incomingList = [];
    await _tick(700);
    expect(api.incomingCalls, 2);
    expect(incoming.items, isEmpty);
  });
}
