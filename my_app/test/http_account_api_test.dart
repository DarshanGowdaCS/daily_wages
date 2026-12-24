import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:my_app/account_api.dart';
import 'package:my_app/auth_api.dart';
import 'package:my_app/http_backend.dart';

class _NoRefresh implements AuthApi {
  @override
  Future<OtpChallenge> requestCode(String n, role) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> verifyCode({
    required String challengeId,
    required String code,
    String? name,
    String? language,
  }) => throw UnimplementedError();

  @override
  Future<AuthTokens?> refresh(String refreshToken) async => null;
}

void main() {
  late HttpServer server;
  late HttpAccountApi api;
  late MemoryTokenStore store;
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
    store = MemoryTokenStore()
      ..tokens = AuthTokens(
        accessToken: 'a',
        refreshToken: 'r',
        accessExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
    api = HttpAccountApi(
      BackendClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        bearerToken: () async => 'tok',
      ),
      SessionTokens(store: store, auth: _NoRefresh()),
    );
  });

  tearDown(() => server.close(force: true));

  Future<AccountError> failure(Future<Object?> Function() call) async {
    try {
      await call();
    } on AccountApiException catch (e) {
      return e.error;
    }
    fail('expected an AccountApiException');
  }

  const challenge = {
    'challengeId': 'c1',
    'maskedDestination': '+91 ******3210',
    'expiresInSeconds': 300,
    'resendAfterSeconds': 30,
  };

  test(
    'phone change goes through both numbers and ends with the new one',
    () async {
      reply = {'stage': 'currentNumber', ...challenge};
      final first = await api.beginPhoneChange('9123456780');
      expect(requests.last.path, '/account/phone-change');
      expect(requests.last.body, {'newPhone': '9123456780'});
      expect(first.stage, PhoneChangeStage.currentNumber);
      expect(first.challenge.id, 'c1');
      expect(first.challenge.maskedDestination, '+91 ******3210');

      reply = {'stage': 'newNumber', ...challenge, 'challengeId': 'c2'};
      final second = await api.verifyPhoneChange(
        challengeId: 'c1',
        otp: '123456',
      );
      expect(requests.last.body, {'challengeId': 'c1', 'code': '123456'});
      expect(second.next?.stage, PhoneChangeStage.newNumber);
      expect(second.next?.challenge.id, 'c2');

      reply = {'phone': '+919123456780'};
      final done = await api.verifyPhoneChange(
        challengeId: 'c2',
        otp: '654321',
      );
      expect(done.verifiedPhone, '9123456780');
      expect(done.next, isNull);
    },
  );

  test('server errors become the errors the screens understand', () async {
    status = 400;
    reply = {'error': 'invalid_code'};
    expect(
      await failure(() => api.verifyPhoneChange(challengeId: 'c', otp: '1')),
      AccountError.invalidOtp,
    );
    status = 409;
    reply = {'error': 'phone_in_use'};
    expect(
      await failure(() => api.verifyPhoneChange(challengeId: 'c', otp: '1')),
      AccountError.phoneInUse,
    );
    status = 429;
    reply = {'error': 'rate_limited'};
    expect(await failure(() => api.resendOtp('c')), AccountError.rateLimited);
    status = 403;
    reply = {'error': 'reauth_required'};
    expect(
      await failure(() => api.requestDeletion(reauthToken: 't')),
      AccountError.otpExpired,
    );
    status = 401;
    reply = {'error': 'unauthorized'};
    expect(
      await failure(api.startDeletionVerification),
      AccountError.sessionExpired,
    );
  });

  test('deletion needs a code, then the proof it returns', () async {
    reply = challenge;
    final started = await api.startDeletionVerification();
    expect(requests.last.path, '/account/deletion/otp');
    expect(started.id, 'c1');

    reply = {'reauthToken': 'proof', 'expiresInSeconds': 600};
    final token = await api.verifyDeletionOtp(challengeId: 'c1', otp: '123456');
    expect(token, 'proof');

    reply = {'status': 'completed', 'reference': 'ref-1'};
    final receipt = await api.requestDeletion(reauthToken: token);
    expect(requests.last.body, {'reauthToken': 'proof'});
    expect(receipt.status, DeletionStatus.completed);
    expect(receipt.reference, 'ref-1');
  });

  test('resend returns a fresh challenge', () async {
    reply = {...challenge, 'challengeId': 'c9'};
    final next = await api.resendOtp('c1');
    expect(requests.last.path, '/account/otp/resend');
    expect(requests.last.body, {'challengeId': 'c1'});
    expect(next.id, 'c9');
  });

  test(
    'sign-out clears the tokens even when the server is unreachable',
    () async {
      await server.close(force: true);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      try {
        await api.signOut();
      } on Object {
        // The network error may surface; the tokens must be gone either way.
      }
      expect(store.tokens, isNull);
    },
  );
}
