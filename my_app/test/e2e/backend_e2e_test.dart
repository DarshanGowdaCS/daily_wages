// End to end: the real HTTP clients against the reference backend in /server.

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/account_api.dart';
import 'package:my_app/contact_access.dart';
import 'package:my_app/http_backend.dart';
import 'package:my_app/incoming_requests.dart';
import 'package:my_app/job_request.dart';
import 'package:my_app/models.dart';
import 'package:my_app/request_flow.dart';
import 'package:my_app/worker_directory.dart';

import 'dev_backend.dart';

final _bangalore = SearchArea.near(12.97, 77.59);

Future<AccountError?> _error(Future<Object?> Function() call) async {
  try {
    await call();
    return null;
  } on AccountApiException catch (e) {
    return e.error;
  }
}

AvailableWorker _worker(int id) => AvailableWorker(
  id: id,
  name: 'w$id',
  skill: Skill.electrician,
  distanceKm: 1,
);

void main() {
  group('search', () {
    setUp(startBackend);
    tearDown(() => stopBackend());

    test('is authenticated', () async {
      final dir = HttpWorkerDirectory(backendClient(null));
      expect(
        await _error(
          () => dir.searchWorkers(
            WorkerQuery(area: _bangalore, skills: [Skill.electrician]),
          ),
        ),
        AccountError.sessionExpired,
      );
    });

    test('returns available workers with ANY skill, nearest first', () async {
      final dir = HttpWorkerDirectory(backendClient('business:b1'));
      final page = await dir.searchWorkers(
        WorkerQuery(
          area: _bangalore,
          skills: [Skill.electrician, Skill.plumber],
        ),
      );
      // Worker 5 is switched off and worker 3 is outside 5 km.
      expect([for (final w in page.workers) w.id], [1, 2]);
      expect(
        page.workers.first.distanceKm,
        lessThan(page.workers.last.distanceKm),
      );
      expect(page.nextCursor, isNull);
      final pos = page.workers.first.approximatePosition!;
      expect(pos.latitude, closeTo(12.975, 0.006));
    });

    test('radius is only widened by asking for it', () async {
      final dir = HttpWorkerDirectory(backendClient('business:b1'));
      Future<List<int>> ids(int km) async => [
        for (final w in (await dir.searchWorkers(
          WorkerQuery(
            area: _bangalore,
            skills: [Skill.electrician],
            radiusKm: km,
          ),
        )).workers)
          w.id,
      ];
      expect(await ids(5), [1]);
      expect(await ids(20), [1, 3]);
    });

    test('pages with a cursor and does not repeat a worker', () async {
      final dir = HttpWorkerDirectory(backendClient('business:b1'));
      final query = WorkerQuery(
        area: _bangalore,
        skills: [Skill.electrician, Skill.plumber, Skill.painter],
        radiusKm: 20,
      );
      final first = await dir.searchWorkers(query, pageSize: 2);
      expect(first.workers, hasLength(2));
      expect(first.nextCursor, isNotNull);
      final second = await dir.searchWorkers(
        query,
        pageSize: 2,
        cursor: first.nextCursor,
      );
      final all = [...first.workers, ...second.workers].map((w) => w.id);
      expect(all.toSet(), hasLength(all.length));
      expect(second.nextCursor, isNull);
    });
  });

  group('contact', () {
    setUp(startBackend);
    tearDown(() => stopBackend());

    test('needs a subscription and the worker\'s consent', () async {
      Future<ContactAccessStatus> ask(String token, int id) async =>
          (await HttpContactAccessService(backendClient(token))
                  .requestContact(id))
              .status;
      expect(
        await ask('business:b1', 1),
        ContactAccessStatus.subscriptionRequired,
      );
      expect(
        await ask('business:b1:subscribed', 1),
        ContactAccessStatus.granted,
      );
      expect(
        await ask('business:b1:subscribed', 3),
        ContactAccessStatus.workerNotSharing,
      );
      expect(
        await ask('business:b1:subscribed', 99),
        ContactAccessStatus.notFound,
      );
    });
  });

  group('requests', () {
    setUp(startBackend);
    tearDown(() => stopBackend());

    test('worker accepts and the business sees it live', () async {
      final business = HttpRequestApi(backendClient('business:b1'));
      final worker = HttpRequestApi(backendClient('worker:1'));
      final incoming = IncomingRequests(worker)..start();
      addTearDown(incoming.dispose);
      final flow = RequestFlow(api: business, worker: _worker(1));
      addTearDown(flow.dispose);

      await flow.send(Skill.electrician, _bangalore);
      expect(flow.phase, RequestPhase.waiting);

      // The worker sees it over the live connection, without the business phone.
      await until(() => incoming.items.length == 1);
      final seen = incoming.items.single;
      expect(seen.businessName, 'Business b1');
      expect(seen.skill, Skill.electrician);

      expect(
        await incoming.respond(seen.id, accept: true),
        RespondOutcome.accepted,
      );
      await until(() => flow.phase == RequestPhase.accepted);
      expect(incoming.items, isEmpty);
    });

    test('worker declines', () async {
      final business = HttpRequestApi(backendClient('business:b1'));
      final incoming = IncomingRequests(
        HttpRequestApi(backendClient('worker:2')),
      )..start();
      addTearDown(incoming.dispose);
      final flow = RequestFlow(api: business, worker: _worker(2));
      addTearDown(flow.dispose);

      await flow.send(Skill.plumber, _bangalore);
      await until(() => incoming.items.length == 1);
      expect(
        await incoming.respond(incoming.items.single.id, accept: false),
        RespondOutcome.declined,
      );
      await until(() => flow.phase == RequestPhase.declined);
      // After a decline a new request can be sent.
      expect(flow.canSend, isTrue);
    });

    test('business cancels and the worker no longer sees it', () async {
      final incoming = IncomingRequests(
        HttpRequestApi(backendClient('worker:1')),
      )..start();
      addTearDown(incoming.dispose);
      final flow = RequestFlow(
        api: HttpRequestApi(backendClient('business:b1')),
        worker: _worker(1),
      );
      addTearDown(flow.dispose);

      await flow.send(Skill.electrician, _bangalore);
      await until(() => incoming.items.length == 1);
      await flow.cancel();
      await until(() => flow.phase == RequestPhase.cancelled);
      await until(() => incoming.items.isEmpty);
    });

    test('a second tap or retry never creates a second request', () async {
      final business = HttpRequestApi(backendClient('business:b1'));
      final a = await business.create(
        workerId: 1,
        skill: Skill.electrician,
        area: _bangalore,
        idempotencyKey: 'key-0000-0001',
      );
      final sameKey = await business.create(
        workerId: 1,
        skill: Skill.electrician,
        area: _bangalore,
        idempotencyKey: 'key-0000-0001',
      );
      final newKey = await business.create(
        workerId: 1,
        skill: Skill.electrician,
        area: _bangalore,
        idempotencyKey: 'key-0000-0002',
      );
      expect(sameKey.id, a.id);
      expect(newKey.id, a.id);
      final open = await HttpRequestApi(backendClient('worker:1')).incoming();
      expect(open, hasLength(1));
    });

    test('a finished request cannot change again', () async {
      final business = HttpRequestApi(backendClient('business:b1'));
      final worker = HttpRequestApi(backendClient('worker:1'));
      final r = await business.create(
        workerId: 1,
        skill: Skill.electrician,
        area: _bangalore,
        idempotencyKey: 'key-0000-0003',
      );
      expect(
        (await worker.respond(r.id, accept: true)).status,
        RequestStatus.accepted,
      );
      expect(
        await _error(() => worker.respond(r.id, accept: false)),
        AccountError.gone,
      );
      expect(await _error(() => business.cancel(r.id)), AccountError.gone);
      expect((await business.get(r.id)).status, RequestStatus.accepted);
    });

    test('only the right people can see or answer a request', () async {
      final r = await HttpRequestApi(backendClient('business:b1')).create(
        workerId: 1,
        skill: Skill.electrician,
        area: _bangalore,
        idempotencyKey: 'key-0000-0004',
      );
      final otherBusiness = HttpRequestApi(backendClient('business:b2'));
      final otherWorker = HttpRequestApi(backendClient('worker:2'));
      expect(await _error(() => otherBusiness.get(r.id)), AccountError.gone);
      expect(await _error(() => otherBusiness.cancel(r.id)), AccountError.gone);
      expect(
        await _error(() => otherWorker.respond(r.id, accept: true)),
        AccountError.gone,
      );
      expect(await otherWorker.incoming(), isEmpty);
      // A business cannot accept for the worker.
      expect(
        await _error(
          () =>
              HttpRequestApi(backendClient('business:b1'))
                  .respond(r.id, accept: true),
        ),
        AccountError.failed,
      );
      expect(
        await _error(() => HttpRequestApi(backendClient(null)).get(r.id)),
        AccountError.sessionExpired,
      );
      expect(
        (await HttpRequestApi(backendClient('business:b1')).get(r.id)).status,
        RequestStatus.pending,
      );
    });

    test('an unavailable worker cannot be requested', () async {
      expect(
        await _error(
          () => HttpRequestApi(backendClient('business:b1')).create(
            workerId: 5,
            skill: Skill.electrician,
            area: _bangalore,
            idempotencyKey: 'key-0000-0005',
          ),
        ),
        AccountError.gone,
      );
    });

    test('creation is rate limited', () async {
      final business = HttpRequestApi(backendClient('business:spammer'));
      final worker = HttpRequestApi(backendClient('worker:1'));
      AccountError? last;
      for (var i = 0; i < 12 && last == null; i++) {
        last = await _error(() async {
          final r = await business.create(
            workerId: 1,
            skill: Skill.electrician,
            area: _bangalore,
            idempotencyKey: 'spam-key-$i-0000',
          );
          await business.cancel(r.id);
          return null;
        });
      }
      expect(last, AccountError.rateLimited);
      expect(await worker.incoming(), isEmpty);
    });

    test('a worker who goes offline stops receiving new requests', () async {
      await backendClient('worker:1')
          .send('POST', '/workers/me/availability', json: {'available': false});
      final page = await HttpWorkerDirectory(backendClient('business:b1'))
          .searchWorkers(
            WorkerQuery(area: _bangalore, skills: [Skill.electrician]),
          );
      expect(page.workers, isEmpty);
    });
  });

  group('expiry', () {
    setUp(() => startBackend(ttl: 2));
    tearDown(() => stopBackend());

    test('an unanswered request expires on both sides', () async {
      final incoming = IncomingRequests(
        HttpRequestApi(backendClient('worker:1')),
      )..start();
      addTearDown(incoming.dispose);
      final flow = RequestFlow(
        api: HttpRequestApi(backendClient('business:b1')),
        worker: _worker(1),
      );
      addTearDown(flow.dispose);

      await flow.send(Skill.electrician, _bangalore);
      expect(flow.phase, RequestPhase.waiting);
      await until(() => flow.phase == RequestPhase.expired);
      await until(() => incoming.items.isEmpty);
      expect(flow.canSend, isTrue);
    });
  });
}
