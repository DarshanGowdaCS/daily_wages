import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:my_app/account_api.dart';
import 'package:my_app/http_backend.dart';
import 'package:my_app/models.dart';
import 'package:my_app/worker_api.dart';

void main() {
  group('HttpWorkerApi', () {
    late HttpServer server;
    late HttpWorkerApi api;
    final requests = <({String method, String path, Object? body})>[];
    var status = 200;
    Object? reply;

    setUp(() async {
      requests.clear();
      status = 200;
      reply = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final text = await utf8.decoder.bind(req).join();
        requests.add((
          method: req.method,
          path: req.uri.path,
          body: text.isEmpty ? null : jsonDecode(text),
        ));
        req.response.statusCode = status;
        if (reply != null) req.response.write(jsonEncode(reply));
        await req.response.close();
      });
      api = HttpWorkerApi(
        BackendClient(
          baseUrl: 'http://127.0.0.1:${server.port}',
          bearerToken: () async => 'tok',
        ),
      );
    });

    tearDown(() => server.close(force: true));

    test('sends availability and skills in the server format', () async {
      reply = {'ok': true};
      await api.updateAvailability(available: false);
      await api.updateSkills({Skill.mason, Skill.painter});

      expect(requests[0].method, 'POST');
      expect(requests[0].path, '/workers/me/availability');
      expect(requests[0].body, {'available': false});
      expect(requests[1].method, 'PUT');
      expect(requests[1].path, '/workers/me/skills');
      expect((requests[1].body! as Map)['skillIds'], ['mason', 'painter']);
    });

    test('reads the worker profile', () async {
      reply = {
        'name': 'Ravi',
        'skillIds': ['plumber', 'not_a_skill'],
        'available': true,
        'allowContact': false,
      };
      final p = await api.fetchProfile();
      expect(p.name, 'Ravi');
      expect(p.skills, {Skill.plumber});
      expect(p.available, isTrue);
      expect(p.allowContact, isFalse);
    });

    test('profile update sends only the given fields', () async {
      reply = {'ok': true};
      await api.updateProfile(allowContact: true);
      expect(requests.single.path, '/workers/me/profile');
      expect(requests.single.body, {'allowContact': true});
    });

    test('a failed call throws so the screen can roll back', () async {
      status = 500;
      expect(() => api.updateAvailability(available: true), throwsA(anything));
      status = 401;
      await expectLater(
        api.updateSkills({Skill.mason}),
        throwsA(
          isA<AccountApiException>().having(
            (e) => e.error,
            'error',
            AccountError.sessionExpired,
          ),
        ),
      );
    });
  });
}
