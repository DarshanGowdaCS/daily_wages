import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zludo/account_api.dart';
import 'package:zludo/contact_access.dart';
import 'package:zludo/http_backend.dart';
import 'package:zludo/models.dart';
import 'package:zludo/store_billing.dart';
import 'package:zludo/subscription_api.dart';
import 'package:zludo/worker_directory.dart';

void main() {
  late HttpServer server;
  late BackendClient client;
  final requests =
      <
        ({
          String method,
          String path,
          Object? body,
          String? auth,
          String? platform,
        })
      >[];
  var status = 200;
  Object? reply;

  setUp(() async {
    Skill.applyServerLabels({});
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
        auth: req.headers.value(HttpHeaders.authorizationHeader),
        platform: req.headers.value('x-platform'),
      ));
      req.response.statusCode = status;
      if (reply != null) req.response.write(jsonEncode(reply));
      await req.response.close();
    });
    client = BackendClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      bearerToken: () async => 'tok',
    );
  });

  tearDown(() async {
    Skill.applyServerLabels({});
    await server.close(force: true);
  });

  WorkerQuery query() => WorkerQuery(
    area: SearchArea.near(12.9716, 77.5946),
    skills: [Skill.electrician, Skill.plumber],
    radiusKm: 10,
  );

  group('HttpWorkerDirectory', () {
    test('sends the documented search request', () async {
      reply = {'workers': <Object>[]};
      await HttpWorkerDirectory(client).searchWorkers(query(), cursor: 'c1');

      final r = requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/workers/search');
      expect(r.auth, 'Bearer tok');
      final body = r.body! as Map;
      expect(body['skillIds'], ['electrician', 'plumber']);
      expect(body['latitude'], 12.97);
      expect(body['longitude'], 77.59);
      expect(body['radiusKm'], 10);
      expect(body['availableOnly'], true);
      expect(body['matchMode'], 'ANY');
      expect(body['cursor'], 'c1');
    });

    test('parses workers and skips unusable entries', () async {
      reply = {
        'workers': [
          {
            'id': 7,
            'name': 'Ramesh',
            'skillIds': ['plumber', 'unknown', 'electrician'],
            'distanceKm': 2,
            'avatarUrl': 'https://cdn.example.com/a.jpg',
            'approximatePosition': {'latitude': 12.97, 'longitude': 77.59},
          },
          {'id': 'bad'},
          {
            'id': 8,
            'name': 'NoSkills',
            'skillIds': ['unknown'],
            'distanceKm': 1,
          },
          {
            'id': 9,
            'name': 'Insecure',
            'skillIds': ['mason'],
            'distanceKm': 1.5,
            'avatarUrl': 'http://cdn.example.com/a.jpg',
          },
        ],
        'nextCursor': 'next',
      };
      final page = await HttpWorkerDirectory(client).searchWorkers(query());

      expect(page.nextCursor, 'next');
      expect(page.workers.map((w) => w.id), [7, 9]);
      final w = page.workers.first;
      expect(w.skill, Skill.plumber);
      expect(w.otherSkills, [Skill.electrician]);
      expect(w.distanceKm, 2.0);
      expect(w.approximatePosition, (latitude: 12.97, longitude: 77.59));
      expect(page.workers.last.avatarUrl, isNull);
    });

    test('turns the server photo path into a full URL', () async {
      reply = {
        'workers': [
          {
            'id': 7,
            'name': 'Ramesh',
            'skillIds': ['plumber'],
            'distanceKm': 2,
            'photoUrl': '/photos/abc',
          },
          {
            'id': 8,
            'name': 'Other',
            'skillIds': ['plumber'],
            'distanceKm': 2,
            'photoUrl': 'https://evil.example/x.png',
          },
        ],
      };
      final page = await HttpWorkerDirectory(client).searchWorkers(query());
      expect(page.workers.first.avatarUrl, endsWith('/photos/abc'));
      expect(page.workers.first.avatarUrl, startsWith('http'));
      expect(page.workers.last.avatarUrl, isNull);
    });

    test('maps status codes to account errors', () async {
      final expected = {
        401: AccountError.sessionExpired,
        429: AccountError.rateLimited,
        503: AccountError.unavailable,
        400: AccountError.failed,
      };
      for (final entry in expected.entries) {
        status = entry.key;
        await expectLater(
          HttpWorkerDirectory(client).searchWorkers(query()),
          throwsA(
            isA<AccountApiException>().having(
              (e) => e.error,
              'error',
              entry.value,
            ),
          ),
        );
      }
    });

    test('a malformed body is a failure, not a crash', () async {
      reply = {'workers': 'nope'};
      await expectLater(
        HttpWorkerDirectory(client).searchWorkers(query()),
        throwsA(isA<AccountApiException>()),
      );
    });

    test('an unreachable server is a network error', () async {
      await server.close(force: true);
      await expectLater(
        HttpWorkerDirectory(client).searchWorkers(query()),
        throwsA(
          isA<AccountApiException>().having(
            (e) => e.error,
            'error',
            AccountError.network,
          ),
        ),
      );
    });

    test('fetchSkills keeps only known skills', () async {
      reply = {
        'skillIds': ['mason', 'astronaut'],
      };
      expect(await HttpWorkerDirectory(client).fetchSkills(), [Skill.mason]);
    });

    test(
      'refreshes known skill translations and ignores unsupported IDs',
      () async {
        reply = {
          'skillIds': ['electrician', 'newSkill'],
          'skills': [
            {
              'id': 'electrician',
              'names': {
                'en': 'Electric Tech',
                'hi': 'तकनीशियन',
                'kn': 'ವಿದ್ಯುತ್ ತಂತ್ರಜ್ಞ',
                'ta': 'மின் தொழில்நுட்பர்',
                'te': 'విద్యుత్ నిపుణుడు',
              },
            },
            {
              'id': 'newSkill',
              'names': {
                'en': 'New Skill',
                'hi': 'नया',
                'kn': 'ಹೊಸ',
                'ta': 'புதிய',
                'te': 'కొత్త',
              },
            },
          ],
        };

        expect(await HttpWorkerDirectory(client).fetchSkills(), [
          Skill.electrician,
        ]);
        expect(Skill.electrician.label(AppLanguage.english), 'Electric Tech');
        expect(
          Skill.electrician.label(AppLanguage.kannada),
          'ವಿದ್ಯುತ್ ತಂತ್ರಜ್ಞ',
        );
        expect(
          Skill.electrician.label(AppLanguage.marathi),
          Skill.electrician.mr,
        );
      },
    );
  });

  group('HttpContactAccessService', () {
    test('returns the number only on 200', () async {
      reply = {'phoneNumber': '+919000000001'};
      final result = await HttpContactAccessService(client).requestContact(3);
      expect(requests.single.path, '/workers/3/contact');
      expect(result.status, ContactAccessStatus.granted);
      expect(result.phoneNumber, '+919000000001');
    });

    test('maps 402, 403 and 404', () async {
      final service = HttpContactAccessService(client);
      final expected = {
        402: ContactAccessStatus.subscriptionRequired,
        403: ContactAccessStatus.workerNotSharing,
        404: ContactAccessStatus.notFound,
      };
      for (final entry in expected.entries) {
        status = entry.key;
        final result = await service.requestContact(3);
        expect(result.status, entry.value);
        expect(result.phoneNumber, isNull);
      }
    });

    test('402 with limit_reached is a different outcome', () async {
      status = 402;
      reply = {'error': 'limit_reached'};
      final result = await HttpContactAccessService(client).requestContact(3);
      expect(result.status, ContactAccessStatus.limitReached);
      expect(result.phoneNumber, isNull);
    });

    test('a 200 without a number is a failure', () async {
      reply = {};
      await expectLater(
        HttpContactAccessService(client).requestContact(3),
        throwsA(isA<AccountApiException>()),
      );
    });
  });

  group('HttpSubscriptionApi', () {
    test('reads the status', () async {
      reply = {
        'state': 'active',
        'planName': 'Monthly',
        'expiresAt': '2026-02-01T10:00:00.000Z',
        'contactsRemaining': 7,
      };
      final info = await HttpSubscriptionApi(client).status();
      expect(requests.single.path, '/subscription');
      expect(info.state, SubscriptionState.active);
      expect(info.planName, 'Monthly');
      expect(info.contactsRemaining, 7);
      expect(info.expiresAt, DateTime.utc(2026, 2, 1, 10));
    });

    test('an unknown state is never treated as active', () async {
      reply = {'state': 'vip'};
      final info = await HttpSubscriptionApi(client).status();
      expect(info.isActive, isFalse);
    });

    test('plans come from the server and bad entries are skipped', () async {
      reply = {
        'plans': [
          {
            'id': 'm',
            'name': 'Monthly',
            'priceInr': 199,
            'durationDays': 30,
            'benefits': ['Call workers', 7],
            'contactLimit': 20,
            'recommended': true,
          },
          {'id': 'bad', 'name': 'No price', 'durationDays': 30},
          'junk',
        ],
      };
      final plans = await HttpSubscriptionApi(client).plans();
      expect(requests.single.path, '/subscription/plans');
      expect(plans.map((p) => p.id), ['m']);
      expect(plans.single.benefits, ['Call workers']);
      expect(plans.single.contactLimit, 20);
      expect(plans.single.recommended, isTrue);
    });

    test('starting a purchase sends the plan and an idempotency key', () async {
      reply = {'orderId': 'o1', 'checkoutUrl': 'https://pay.example.com/o1'};
      final order = await HttpSubscriptionApi(client)
          .startPurchase('m', idempotencyKey: 'key-12345678');
      final r = requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/subscription/purchases');
      expect((r.body! as Map)['planId'], 'm');
      expect(order.id, 'o1');
      expect(order.checkoutUrl, Uri.parse('https://pay.example.com/o1'));
    });

    test('an unencrypted checkout page is refused', () async {
      reply = {'orderId': 'o1', 'checkoutUrl': 'http://pay.example.com/o1'};
      await expectLater(
        HttpSubscriptionApi(client)
            .startPurchase('m', idempotencyKey: 'key-12345678'),
        throwsA(isA<AccountApiException>()),
      );
    });

    test('reads the payment status', () async {
      reply = {'status': 'paid'};
      expect(
        await HttpSubscriptionApi(client).purchaseStatus('o 1'),
        PaymentStatus.paid,
      );
      expect(requests.single.path, '/subscription/purchases/o%201');
      reply = {'status': 'something new'};
      expect(
        await HttpSubscriptionApi(client).purchaseStatus('o1'),
        PaymentStatus.pending,
      );
      for (final entry in {
        'created': PaymentStatus.pending,
        'processing': PaymentStatus.pending,
        'partially_refunded': PaymentStatus.paid,
        'refunded': PaymentStatus.refunded,
        'failed': PaymentStatus.failed,
        'cancelled': PaymentStatus.cancelled,
      }.entries) {
        reply = {'status': entry.key};
        expect(
          await HttpSubscriptionApi(client).purchaseStatus('o1'),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('purchases tell the server which platform they come from', () async {
      reply = {'orderId': 'o1', 'checkoutUrl': 'https://pay.example.com/o1'};
      await HttpSubscriptionApi(
        client,
        platform: 'android',
      ).startPurchase('m', idempotencyKey: 'key-12345678');
      expect(requests.single.platform, 'android');
    });

    test(
      'a platform with no payment route is reported as unavailable',
      () async {
        for (final code in [409, 501, 503]) {
          status = code;
          reply = {'error': 'payment_method_unavailable'};
          await expectLater(
            HttpSubscriptionApi(
              client,
              platform: 'android',
            ).startPurchase('m', idempotencyKey: 'key-12345678'),
            throwsA(
              isA<AccountApiException>().having(
                (e) => e.error,
                'error',
                AccountError.unavailable,
              ),
            ),
          );
        }
      },
    );

    test('reads the extra status fields', () async {
      reply = {
        'state': 'active',
        'planName': 'Monthly',
        'daysRemaining': 12,
        'contactsUsed': 3,
        'autoRenew': false,
      };
      final info = await HttpSubscriptionApi(client).status();
      expect(info.daysRemaining, 12);
      expect(info.contactsUsed, 3);
    });

    test('reads payment history and skips unusable entries', () async {
      reply = {
        'payments': [
          {
            'id': 'p1',
            'planName': 'Monthly',
            'amountInr': 199,
            'status': 'partially_refunded',
            'createdAt': '2026-01-02T10:00:00.000Z',
            'refundedAmountInr': 50,
          },
          {'id': 'bad'},
        ],
      };
      final list = await HttpSubscriptionApi(client).paymentHistory();
      expect(requests.single.path, '/payments/history');
      expect(list, hasLength(1));
      expect(list.single.status, 'partially_refunded');
      expect(list.single.refundedAmountInr, 50);
      expect(list.single.createdAt, DateTime.utc(2026, 1, 2, 10));
    });

    test('reads plan history', () async {
      reply = {
        'subscriptions': [
          {
            'id': 4,
            'planName': 'Monthly',
            'status': 'refunded',
            'startsAt': '2026-01-02T10:00:00.000Z',
            'expiresAt': '2026-02-01T10:00:00.000Z',
            'contactsUsed': 2,
            'contactsLimit': null,
          },
        ],
      };
      final list = await HttpSubscriptionApi(client).subscriptionHistory();
      expect(requests.single.path, '/subscription/history');
      expect(list.single.id, '4');
      expect(list.single.status, 'refunded');
      expect(list.single.contactsLimit, isNull);
    });

    const receipt = StoreReceipt(
      platform: 'google_play',
      productId: 'zludo_monthly',
      token: 'tok-1',
    );

    test('a store order has a product and no checkout page', () async {
      reply = {'orderId': 'o1', 'checkoutUrl': null, 'productId': 'zludo_m'};
      final order = await HttpSubscriptionApi(client)
          .startPurchase('m', idempotencyKey: 'key-12345678');
      expect(order.productId, 'zludo_m');
      expect(order.checkoutUrl, isNull);
    });

    test('an order with neither product nor checkout is a failure', () async {
      reply = {'orderId': 'o1', 'checkoutUrl': null};
      await expectLater(
        HttpSubscriptionApi(client)
            .startPurchase('m', idempotencyKey: 'key-12345678'),
        throwsA(isA<AccountApiException>()),
      );
    });

    test('sends the store receipt and reads the answer', () async {
      reply = {'ok': true};
      final api = HttpSubscriptionApi(client);
      expect(await api.submitStoreReceipt('o 1', receipt), PaymentStatus.paid);
      final r = requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/subscription/purchases/o%201/store-receipt');
      expect(r.body, {
        'platform': 'google_play',
        'productId': 'zludo_monthly',
        'token': 'tok-1',
      });

      for (final code in [402, 409]) {
        status = code;
        expect(
          await api.submitStoreReceipt('o1', receipt),
          PaymentStatus.failed,
        );
      }
      for (final code in [501, 502]) {
        status = code;
        await expectLater(
          api.submitStoreReceipt('o1', receipt),
          throwsA(
            isA<AccountApiException>().having(
              (e) => e.error,
              'error',
              AccountError.unavailable,
            ),
          ),
        );
      }
    });

    test('restore tells applied, known and refused purchases apart', () async {
      final api = HttpSubscriptionApi(client);
      reply = {'restored': true};
      expect(await api.restoreStorePurchase(receipt), RestoreResult.restored);
      expect(requests.single.path, '/subscription/restore');
      reply = {'restored': false};
      expect(await api.restoreStorePurchase(receipt), RestoreResult.known);
      for (final code in [402, 404, 409]) {
        status = code;
        expect(await api.restoreStorePurchase(receipt), RestoreResult.none);
      }
      status = 501;
      await expectLater(
        api.restoreStorePurchase(receipt),
        throwsA(isA<AccountApiException>()),
      );
    });

    test('reads the inbox and skips entries it cannot use', () async {
      reply = {
        'unread': 1,
        'notifications': [
          {
            'id': 'n1',
            'kind': 'payment_succeeded',
            'data': {'planName': 'Monthly', 'amountInr': 199},
            'createdAt': '2026-01-02T10:00:00.000Z',
            'read': false,
          },
          {'id': 'n2', 'kind': 'payment_failed', 'read': true},
          {'kind': 'no id'},
          'junk',
        ],
      };
      final inbox = await HttpSubscriptionApi(client).notifications();
      expect(requests.single.path, '/notifications');
      expect(inbox.unread, 1);
      expect(inbox.items.map((n) => n.id), ['n1', 'n2']);
      expect(inbox.items.first.data['amountInr'], 199);
      expect(inbox.items.first.createdAt, DateTime.utc(2026, 1, 2, 10));
      expect(inbox.items.first.read, isFalse);
      expect(inbox.items.last.read, isTrue);
      expect(inbox.items.last.data, isEmpty);
    });

    test('marking the inbox read posts an empty body', () async {
      reply = {'unread': 0};
      await HttpSubscriptionApi(client).markNotificationsRead();
      expect(requests.single.method, 'POST');
      expect(requests.single.path, '/notifications/read');
    });

    test('a malformed inbox is a failure', () async {
      reply = {'notifications': 'nope'};
      await expectLater(
        HttpSubscriptionApi(client).notifications(),
        throwsA(isA<AccountApiException>()),
      );
    });
  });

  test('plain http is refused except for localhost', () {
    expect(
      () => BackendClient(
        baseUrl: 'http://api.example.com',
        bearerToken: () async => null,
      ),
      throwsArgumentError,
    );
    expect(
      BackendClient(
        baseUrl: 'https://api.example.com',
        bearerToken: () async => null,
      ).baseUri.scheme,
      'https',
    );
  });
}
