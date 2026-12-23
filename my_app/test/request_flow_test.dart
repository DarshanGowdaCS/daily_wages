import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/account_api.dart';
import 'package:my_app/job_request.dart';
import 'package:my_app/models.dart';
import 'package:my_app/request_flow.dart';
import 'package:my_app/worker_directory.dart';

import 'fake_request_api.dart';

Future<void> _tick([int ms = 40]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

AccountApiException _err(AccountError e) => AccountApiException(e);

void main() {
  late FakeRequestApi api;
  final area = SearchArea.near(12.97, 77.59);
  final worker = AvailableWorker(
    id: 7,
    name: 'Ravi Kumar',
    skill: Skill.plumber,
    distanceKm: 1.5,
  );
  var keys = 0;

  RequestFlow flow0({List<Duration>? delays, Duration? grace}) => RequestFlow(
    api: api,
    worker: worker,
    reconnectDelays:
        delays ??
        const [Duration(milliseconds: 10), Duration(milliseconds: 10)],
    expiryGrace: grace ?? const Duration(milliseconds: 10),
    newKey: () => 'key-${++keys}',
  );

  setUp(() {
    api = FakeRequestApi();
    keys = 0;
  });

  group('RequestFlow', () {
    test('starts idle and sends nothing until asked', () {
      final flow = flow0();
      expect(flow.phase, RequestPhase.idle);
      expect(flow.canSend, isTrue);
      expect(api.creates, 0);
    });

    test(
      'goes requesting, then waiting once the server has the request',
      () async {
        final gate = api.createGate = Completer<void>();
        final flow = flow0();
        final done = flow.send(Skill.plumber, area);
        await _tick();
        expect(flow.phase, RequestPhase.requesting);
        gate.complete();
        await done;
        expect(flow.phase, RequestPhase.waiting);
        expect(flow.request!.id, 'r1');
        expect(api.watchers, hasLength(1));
        flow.dispose();
      },
    );

    test('is never accepted until the server says so', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      await _tick();
      expect(flow.phase, RequestPhase.waiting);
      api.lastWatcher.add(jobRequest(status: RequestStatus.accepted));
      await _tick();
      expect(flow.phase, RequestPhase.accepted);
      expect(flow.canSend, isFalse);
      flow.dispose();
    });

    for (final c in {
      RequestStatus.declined: RequestPhase.declined,
      RequestStatus.expired: RequestPhase.expired,
      RequestStatus.cancelled: RequestPhase.cancelled,
    }.entries) {
      test(
        'shows ${c.key.name} from a server update and allows a new one',
        () async {
          final flow = flow0();
          await flow.send(Skill.plumber, area);
          api.lastWatcher.add(jobRequest(status: c.key));
          await _tick();
          expect(flow.phase, c.value);
          expect(flow.canSend, isTrue);
          flow.dispose();
        },
      );
    }

    test(
      'a second tap while sending or waiting creates nothing more',
      () async {
        api.createGate = Completer<void>();
        final flow = flow0();
        final first = flow.send(Skill.plumber, area);
        await flow.send(Skill.plumber, area);
        expect(api.creates, 1);
        api.createGate!.complete();
        await first;
        await flow.send(Skill.plumber, area);
        expect(api.creates, 1);
        flow.dispose();
      },
    );

    test('a failed send reports the error and may be retried', () async {
      api.createError = _err(AccountError.unavailable);
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      expect(flow.phase, RequestPhase.failed);
      expect(flow.error, AccountError.unavailable);
      expect(flow.request, isNull);
      expect(flow.canSend, isTrue);
      api.createError = null;
      await flow.send(Skill.plumber, area);
      expect(flow.phase, RequestPhase.waiting);
      flow.dispose();
    });

    test(
      'a lost reply is retried with the same key, other errors with a new one',
      () async {
        final flow = flow0();
        api.createError = _err(AccountError.network);
        await flow.send(Skill.plumber, area);
        await flow.send(Skill.plumber, area);
        expect(api.createKeys, ['key-1', 'key-1']);

        api.createError = _err(AccountError.rateLimited);
        await flow.send(Skill.plumber, area);
        await flow.send(Skill.plumber, area);
        expect(api.createKeys.last, isNot('key-1'));
        expect(flow.error, AccountError.rateLimited);
      },
    );

    test('a new request after a final one uses a new key', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      api.lastWatcher.add(jobRequest(status: RequestStatus.declined));
      await _tick();
      await flow.send(Skill.plumber, area);
      expect(api.createKeys, ['key-1', 'key-2']);
      expect(flow.phase, RequestPhase.waiting);
      flow.dispose();
    });

    test('a dropped connection is re-checked and followed again', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      api.getResult = jobRequest(status: RequestStatus.pending);
      await api.lastWatcher.close();
      await _tick(120);
      expect(api.gets, greaterThanOrEqualTo(1));
      expect(api.watchers, hasLength(2));
      expect(flow.phase, RequestPhase.waiting);
      api.lastWatcher.add(jobRequest(status: RequestStatus.accepted));
      await _tick();
      expect(flow.phase, RequestPhase.accepted);
      flow.dispose();
    });

    test(
      'an answer missed while disconnected is found by the re-check',
      () async {
        final flow = flow0();
        await flow.send(Skill.plumber, area);
        api.getResult = jobRequest(status: RequestStatus.accepted);
        await api.lastWatcher.close();
        await _tick(120);
        expect(flow.phase, RequestPhase.accepted);
        flow.dispose();
      },
    );

    test('gives up as unconfirmed when the connection keeps failing', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      api.getError = _err(AccountError.network);
      Future<void> dropAll() async {
        for (var i = 0; i < 8; i++) {
          for (final w in api.watchers) {
            if (!w.isClosed) w.addError(_err(AccountError.network));
          }
          await _tick(30);
        }
      }

      await dropAll();
      expect(flow.phase, RequestPhase.failed);
      expect(flow.unconfirmed, isTrue);
      expect(flow.canSend, isFalse);
      expect(flow.phase, isNot(RequestPhase.accepted));
      flow.dispose();
    });

    test('Check Again recovers an unconfirmed request', () async {
      final flow = flow0(delays: const []);
      await flow.send(Skill.plumber, area);
      await api.lastWatcher.close();
      await _tick();
      expect(flow.unconfirmed, isTrue);
      api.getResult = jobRequest(status: RequestStatus.accepted);
      await flow.refresh();
      expect(flow.phase, RequestPhase.accepted);
      flow.dispose();
    });

    test('an expired login stops waiting and says so', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      api.lastWatcher.addError(_err(AccountError.sessionExpired));
      await _tick();
      expect(flow.phase, RequestPhase.failed);
      expect(flow.error, AccountError.sessionExpired);
      flow.dispose();
    });

    test(
      'at the server expiry the app asks once and takes the answer',
      () async {
        api.createResult = jobRequest(
          expiresIn: const Duration(milliseconds: 20),
        );
        final flow = flow0();
        await flow.send(Skill.plumber, area);
        api.getResult = jobRequest(status: RequestStatus.expired);
        await _tick(120);
        expect(api.gets, 1);
        expect(flow.phase, RequestPhase.expired);
        flow.dispose();
      },
    );

    test(
      'a still-pending request after its expiry is not left waiting',
      () async {
        api.createResult = jobRequest(
          expiresIn: const Duration(milliseconds: 20),
        );
        final flow = flow0();
        await flow.send(Skill.plumber, area);
        await _tick(120);
        expect(flow.phase, RequestPhase.failed);
        expect(flow.unconfirmed, isTrue);
        flow.dispose();
      },
    );

    test('cancel shows what the server answers', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      await flow.cancel();
      expect(api.cancels, 1);
      expect(flow.phase, RequestPhase.cancelled);
      flow.dispose();
    });

    test('cancel loses the race to an answer: the answer is shown', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      api.cancelError = _err(AccountError.gone);
      api.getResult = jobRequest(status: RequestStatus.accepted);
      await flow.cancel();
      expect(flow.phase, RequestPhase.accepted);
      flow.dispose();
    });

    test('a failed cancel keeps waiting and reports why', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      api.cancelError = _err(AccountError.network);
      await flow.cancel();
      expect(flow.phase, RequestPhase.waiting);
      expect(flow.cancelError, AccountError.network);
      expect(flow.cancelling, isFalse);
      flow.dispose();
    });

    test('disposing stops listening and timers', () async {
      final flow = flow0();
      await flow.send(Skill.plumber, area);
      flow.dispose();
      await _tick();
      expect(api.lastWatcher.hasListener, isFalse);
    });
  });

  group('RequestCenter', () {
    test('keeps one flow per worker', () {
      final center = RequestCenter(api);
      expect(center.flowFor(worker), same(center.flowFor(worker)));
      center.clear();
    });

    test('announces an answer that arrives while details are closed', () async {
      final center = RequestCenter(api);
      final seen = <RequestPhase>[];
      center.updates.listen((u) => seen.add(u.phase));
      final flow = center.flowFor(worker);
      await flow.send(Skill.plumber, area);
      api.lastWatcher.add(jobRequest(status: RequestStatus.accepted));
      await _tick();
      expect(seen, [RequestPhase.accepted]);
      center.clear();
    });

    test(
      'does not announce what the open details screen already shows',
      () async {
        final center = RequestCenter(api);
        final seen = <RequestPhase>[];
        center.updates.listen((u) => seen.add(u.phase));
        final flow = center.flowFor(worker)..visible = true;
        await flow.send(Skill.plumber, area);
        api.lastWatcher.add(jobRequest(status: RequestStatus.declined));
        await _tick();
        expect(seen, isEmpty);
        center.clear();
      },
    );

    test('does not announce a cancel the business made itself', () async {
      final center = RequestCenter(api);
      final seen = <RequestPhase>[];
      center.updates.listen((u) => seen.add(u.phase));
      final flow = center.flowFor(worker);
      await flow.send(Skill.plumber, area);
      await flow.cancel();
      await _tick();
      expect(seen, isEmpty);
      center.clear();
    });

    test('clear stops following requests', () async {
      final center = RequestCenter(api);
      await center.flowFor(worker).send(Skill.plumber, area);
      center.clear();
      await _tick();
      expect(api.lastWatcher.hasListener, isFalse);
    });
  });
}
