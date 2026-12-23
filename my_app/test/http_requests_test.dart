import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/account_api.dart';
import 'package:my_app/http_backend.dart';
import 'package:my_app/job_request.dart';
import 'package:my_app/models.dart';
import 'package:my_app/worker_directory.dart';

Map<String, Object?> _wire({
  String id = 'r1',
  String status = 'PENDING',
  Object? seconds = 300,
}) => {
  'id': id,
  'workerId': 7,
  'skillId': 'plumber',
  'status': status,
  'businessName': 'Sharma Builders',
  'areaName': 'Sector 12',
  'expiresInSeconds': seconds,
};

void main() {
  late HttpServer server;
  late HttpRequestApi api;
  final seen =
      <
        ({
          String method,
          String path,
          Object? body,
          Map<String, String> headers,
        })
      >[];
  var status = 200;
  Object? reply;
  late void Function(HttpRequest) onEvents;

  setUp(() async {
    seen.clear();
    status = 200;
    reply = null;
    onEvents = (req) async {
      req.response.headers.contentType = ContentType('text', 'event-stream');
      req.response.write(': hello\n\n');
      req.response.write('data: ${jsonEncode(_wire(status: 'ACCEPTED'))}\n\n');
      await req.response.close();
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      seen.add((
        method: req.method,
        path: req.uri.path,
        body: text.isEmpty ? null : jsonDecode(text),
        headers: {
          'auth': req.headers.value(HttpHeaders.authorizationHeader) ?? '',
          'key': req.headers.value('idempotency-key') ?? '',
        },
      ));
      if (req.uri.path.endsWith('/events')) {
        req.response.bufferOutput = false;
        return onEvents(req);
      }
      req.response.statusCode = status;
      if (reply != null) req.response.write(jsonEncode(reply));
      await req.response.close();
    });
    api = HttpRequestApi(
      BackendClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        bearerToken: () async => 'tok',
        timeout: const Duration(seconds: 3),
      ),
    );
  });

  tearDown(() => server.close(force: true));

  test(
    'create sends the skill, the approximate area and the idempotency key',
    () async {
      reply = _wire();
      final request = await api.create(
        workerId: 7,
        skill: Skill.plumber,
        area: SearchArea.near(12.9716, 77.5946),
        idempotencyKey: 'key-1',
      );

      final r = seen.single;
      expect(r.method, 'POST');
      expect(r.path, '/requests');
      expect(r.headers['auth'], 'Bearer tok');
      expect(r.headers['key'], 'key-1');
      final body = r.body! as Map;
      expect(body['workerId'], 7);
      expect(body['skillId'], 'plumber');
      expect(body['latitude'], 12.97);
      expect(body['longitude'], 77.59);
      expect(body.containsKey('phone'), isFalse);
      expect(request.id, 'r1');
      expect(request.status, RequestStatus.pending);
      expect(request.expiresIn, const Duration(seconds: 300));
      expect(request.businessName, 'Sharma Builders');
    },
  );

  test('accept, decline, cancel and get use the documented routes', () async {
    reply = _wire(status: 'ACCEPTED');
    await api.respond('r1', accept: true);
    await api.respond('r1', accept: false);
    await api.cancel('r1');
    await api.get('r1');
    expect(seen.map((r) => '${r.method} ${r.path}'), [
      'POST /requests/r1/accept',
      'POST /requests/r1/decline',
      'POST /requests/r1/cancel',
      'GET /requests/r1',
    ]);
  });

  test('a final request carries no time left', () async {
    reply = _wire(status: 'DECLINED');
    final request = await api.get('r1');
    expect(request.status, RequestStatus.declined);
    expect(request.expiresIn, isNull);
  });

  test('an unknown status is a failure, never success', () async {
    reply = _wire(status: 'CONFIRMED');
    await expectLater(
      api.get('r1'),
      throwsA(
        isA<AccountApiException>().having(
          (e) => e.error,
          'error',
          AccountError.failed,
        ),
      ),
    );
  });

  test('maps status codes', () async {
    final expected = {
      401: AccountError.sessionExpired,
      409: AccountError.gone,
      410: AccountError.gone,
      429: AccountError.rateLimited,
      503: AccountError.unavailable,
    };
    for (final e in expected.entries) {
      status = e.key;
      await expectLater(
        api.respond('r1', accept: true),
        throwsA(
          isA<AccountApiException>().having((x) => x.error, 'error', e.value),
        ),
      );
    }
  });

  test('incoming lists open requests and skips unusable ones', () async {
    reply = {
      'requests': [
        _wire(),
        {'id': 'bad'},
      ],
    };
    final list = await api.incoming();
    expect(seen.single.path, '/requests/incoming');
    expect(list.map((r) => r.id), ['r1']);
  });

  group('server-sent events', () {
    test('delivers each event and ignores heartbeats', () async {
      final events = await api.watch('r1').toList();
      expect(seen.single.path, '/requests/r1/events');
      expect(events.map((e) => e.status), [RequestStatus.accepted]);
    });

    test('a bad status is reported as an error', () async {
      onEvents = (req) async {
        req.response.statusCode = 401;
        await req.response.close();
      };
      await expectLater(
        api.watch('r1'),
        emitsError(
          isA<AccountApiException>().having(
            (e) => e.error,
            'error',
            AccountError.sessionExpired,
          ),
        ),
      );
    });

    test('a malformed event is skipped', () async {
      onEvents = (req) async {
        req.response.write('data: {not json\n\n');
        req.response.write(
          'data: ${jsonEncode(_wire(status: 'DECLINED'))}\n\n',
        );
        await req.response.close();
      };
      final events = await api.watch('r1').toList();
      expect(events.map((e) => e.status), [RequestStatus.declined]);
    });

    test(
      'stays open until cancelled, and cancelling returns at once',
      () async {
        onEvents = (req) async {
          req.response.write('data: ${jsonEncode(_wire())}\n\n');
          await req.response.flush();
        };
        final got = Completer<void>();
        final sub = api
            .watch('r1')
            .listen((_) => got.complete(), onError: (_) {});
        await got.future.timeout(const Duration(seconds: 3));
        // Cancelling must not wait for another event from the server.
        await sub.cancel().timeout(const Duration(seconds: 2));
      },
    );

    test('an idle link is reported as a network error', () async {
      onEvents = (req) async {
        req.response.write(': start\n\n');
        await req.response.flush();
      };
      final client = BackendClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        bearerToken: () async => null,
      );
      await expectLater(
        client.events(
          '/requests/r1/events',
          idleTimeout: const Duration(milliseconds: 300),
        ),
        emitsError(
          isA<AccountApiException>().having(
            (e) => e.error,
            'error',
            AccountError.network,
          ),
        ),
      );
    });
  });
}
