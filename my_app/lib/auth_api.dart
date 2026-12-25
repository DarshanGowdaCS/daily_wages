import 'dart:async';
import 'dart:typed_data';

import 'account_api.dart';
import 'http_backend.dart';
import 'models.dart';

/// What the server returns after a code is verified.
class AuthSession {
  const AuthSession({
    required this.tokens,
    required this.role,
    required this.nationalNumber,
    required this.name,
    this.language,
    this.photoUrl,
  });

  final AuthTokens tokens;
  final UserRole role;

  /// The 10-digit number, e.g. `9876543210`.
  final String nationalNumber;
  final String name;
  final String? language;

  /// Full URL of the profile picture, when the account has one.
  final String? photoUrl;
}

/// Short-lived access token plus a rotating refresh token. Kept only in secure
/// storage, never in the profile saved with shared preferences.
class AuthTokens {
  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime accessExpiresAt;

  Map<String, Object?> toJson() => {
    'access': accessToken,
    'refresh': refreshToken,
    'expires': accessExpiresAt.toUtc().toIso8601String(),
  };

  static AuthTokens? fromJson(Object? json) {
    if (json is! Map) return null;
    final access = json['access'];
    final refresh = json['refresh'];
    final expires = DateTime.tryParse('${json['expires']}');
    if (access is! String || refresh is! String || expires == null) {
      return null;
    }
    return AuthTokens(
      accessToken: access,
      refreshToken: refresh,
      accessExpiresAt: expires,
    );
  }
}

/// Phone-number sign-in. Codes are checked, rate limited and expired on the
/// server; the app never sees them.
abstract class AuthApi {
  /// [nationalNumber] is the 10-digit mobile number.
  Future<OtpChallenge> requestCode(String nationalNumber, UserRole role);

  Future<AuthSession> verifyCode({
    required String challengeId,
    required String code,
    String? name,
    String? language,
  });

  /// Null when the refresh token is no longer accepted.
  Future<AuthTokens?> refresh(String refreshToken);
}

abstract class TokenStore {
  Future<AuthTokens?> read();
  Future<void> write(AuthTokens tokens);
  Future<void> clear();
}

class MemoryTokenStore implements TokenStore {
  AuthTokens? tokens;

  @override
  Future<AuthTokens?> read() async => tokens;

  @override
  Future<void> write(AuthTokens value) async => tokens = value;

  @override
  Future<void> clear() async => tokens = null;
}

/// Holds the signed-in user's tokens and renews the access token shortly
/// before it expires. Concurrent callers share one refresh.
class SessionTokens {
  SessionTokens({
    required this.store,
    required this.auth,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final TokenStore store;
  final AuthApi auth;
  final DateTime Function() _clock;
  AuthTokens? _current;
  bool _loaded = false;
  Future<AuthTokens?>? _refreshing;

  Future<AuthTokens?> _load() async {
    if (!_loaded) {
      _current = await store.read();
      _loaded = true;
    }
    return _current;
  }

  Future<bool> get hasSession async => (await _load()) != null;

  Future<void> set(AuthTokens tokens) async {
    _current = tokens;
    _loaded = true;
    await store.write(tokens);
  }

  Future<void> clear() async {
    _current = null;
    _loaded = true;
    await store.clear();
  }

  /// The token to send, renewed first when it is about to expire. If renewal
  /// fails because the network is down, the old token is still returned.
  Future<String?> bearerToken() async {
    final tokens = await _load();
    if (tokens == null) return null;
    final soon = _clock().add(const Duration(seconds: 30));
    if (tokens.accessExpiresAt.isAfter(soon)) return tokens.accessToken;
    try {
      final next = await (_refreshing ??= _renew(tokens));
      return next?.accessToken;
    } on Object {
      return tokens.accessToken;
    } finally {
      _refreshing = null;
    }
  }

  Future<AuthTokens?> _renew(AuthTokens old) async {
    final fresh = await auth.refresh(old.refreshToken);
    if (fresh == null) {
      await clear();
      return null;
    }
    await set(fresh);
    return fresh;
  }
}

class HttpAuthApi implements AuthApi {
  HttpAuthApi(this.client, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// A client that sends no Authorization header.
  final BackendClient client;
  final DateTime Function() _clock;

  static AccountApiException _error(int status, Object? body) {
    final code = body is Map ? body['error'] : null;
    if (status == 400 && code == 'invalid_phone') {
      return const AccountApiException(AccountError.invalidNumber);
    }
    if (status == 400 && code == 'invalid_code') {
      return const AccountApiException(AccountError.invalidOtp);
    }
    if (status == 409 && code == 'role_conflict') {
      return const AccountApiException(AccountError.roleConflict);
    }
    if (status == 403 && code == 'account_unavailable') {
      return const AccountApiException(AccountError.accountUnavailable);
    }
    if (status == 502) {
      return const AccountApiException(AccountError.unavailable);
    }
    return BackendClient.errorFor(status);
  }

  @override
  Future<OtpChallenge> requestCode(String nationalNumber, UserRole role) async {
    final res = await client.send(
      'POST',
      '/auth/otp/request',
      json: {
        'phone': nationalNumber,
        'role': role == UserRole.worker ? 'worker' : 'business',
      },
    );
    final body = res.body;
    if (res.status != 200 || body is! Map || body['challengeId'] is! String) {
      throw _error(res.status, body);
    }
    final now = _clock();
    final lastFour = nationalNumber.length >= 4
        ? nationalNumber.substring(nationalNumber.length - 4)
        : '';
    return OtpChallenge(
      id: body['challengeId'] as String,
      maskedDestination: '+91 ******$lastFour',
      expiresAt: now.add(
        Duration(seconds: (body['expiresInSeconds'] as num?)?.toInt() ?? 300),
      ),
      resendAvailableAt: now.add(
        Duration(seconds: (body['resendAfterSeconds'] as num?)?.toInt() ?? 30),
      ),
    );
  }

  AuthTokens? _tokens(Object? body) {
    if (body is! Map) return null;
    final access = body['accessToken'];
    final refresh = body['refreshToken'];
    final seconds = body['expiresInSeconds'];
    if (access is! String || refresh is! String || seconds is! num) return null;
    return AuthTokens(
      accessToken: access,
      refreshToken: refresh,
      accessExpiresAt: _clock().add(Duration(seconds: seconds.toInt())),
    );
  }

  @override
  Future<AuthSession> verifyCode({
    required String challengeId,
    required String code,
    String? name,
    String? language,
  }) async {
    final res = await client.send(
      'POST',
      '/auth/otp/verify',
      json: {
        'challengeId': challengeId,
        'code': code,
        'name': ?name,
        'language': ?language,
      },
    );
    final body = res.body;
    if (res.status != 200) throw _error(res.status, body);
    final tokens = _tokens(body);
    final user = body is Map ? body['user'] : null;
    if (tokens == null || user is! Map) {
      throw const AccountApiException(AccountError.failed);
    }
    final phone = '${user['phone']}';
    final photo = user['photoUrl'];
    final role = switch (user['role']) {
      'worker' => UserRole.worker,
      'business' => UserRole.business,
      _ => null,
    };
    if (role == null || !RegExp(r'^\+91\d{10}$').hasMatch(phone)) {
      throw const AccountApiException(AccountError.failed);
    }
    return AuthSession(
      tokens: tokens,
      role: role,
      nationalNumber: phone.substring(3),
      name: user['name'] is String ? user['name'] as String : '',
      language: user['language'] is String ? user['language'] as String : null,
      photoUrl: photo is String && photo.startsWith('/photos/')
          ? client.absoluteUrl(photo)
          : null,
    );
  }

  @override
  Future<AuthTokens?> refresh(String refreshToken) async {
    final res = await client.send(
      'POST',
      '/auth/refresh',
      json: {'refreshToken': refreshToken},
    );
    if (res.status == 401) return null;
    final tokens = res.status == 200 ? _tokens(res.body) : null;
    if (tokens == null) throw _error(res.status, res.body);
    return tokens;
  }
}

/// Account operations backed by the server: sign-out, phone change and
/// deletion. Photos, consent records and privacy requests stay unavailable
/// until the server provides them.
class HttpAccountApi extends UnavailableAccountApi
    implements ProfileNameApi, ProfileLanguageApi {
  const HttpAccountApi(this.client, this.tokens);

  final BackendClient client;
  final SessionTokens tokens;

  @override
  Future<void> saveName(String name) async {
    final res = await client.send('PATCH', '/me', json: {'name': name});
    if (res.status != 200) throw _fail(res.status, res.body);
  }

  @override
  Future<void> saveLanguage(String code) async {
    final res = await client.send('PATCH', '/me', json: {'language': code});
    if (res.status != 200) throw _fail(res.status, res.body);
  }

  @override
  Future<String> uploadProfilePhoto(
    Uint8List bytes, {
    required String mimeType,
  }) async {
    final res = await client.send(
      'PUT',
      '/me/photo',
      bytes: bytes,
      contentType: mimeType,
    );
    final url = res.body is Map ? (res.body! as Map)['url'] : null;
    if (res.status != 200 || url is! String) throw _fail(res.status, res.body);
    return client.absoluteUrl(url);
  }

  @override
  Future<void> removeProfilePhoto() async {
    final res = await client.send('DELETE', '/me/photo');
    if (res.status != 204 && res.status != 200) {
      throw _fail(res.status, res.body);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await client.send('POST', '/auth/logout');
    } finally {
      await tokens.clear();
    }
  }

  static AccountApiException _fail(int status, Object? body) {
    final code = body is Map ? body['error'] : null;
    if (status == 409 && code == 'phone_in_use') {
      return const AccountApiException(AccountError.phoneInUse);
    }
    if (status == 400 && code == 'same_phone') {
      return const AccountApiException(AccountError.invalidNumber);
    }
    // A proof of identity that is missing, used or older than ten minutes.
    if (status == 403 && code == 'reauth_required') {
      return const AccountApiException(AccountError.otpExpired);
    }
    return HttpAuthApi._error(status, body);
  }

  Future<Map<Object?, Object?>> _post(String path, [Object? json]) async {
    final res = await client.send('POST', path, json: json);
    final body = res.body;
    if (res.status != 200 || body is! Map) throw _fail(res.status, body);
    return body;
  }

  static OtpChallenge _challenge(Map<Object?, Object?> body) {
    final id = body['challengeId'];
    if (id is! String) throw const AccountApiException(AccountError.failed);
    final now = DateTime.now();
    return OtpChallenge(
      id: id,
      maskedDestination: '${body['maskedDestination'] ?? ''}',
      expiresAt: now.add(
        Duration(seconds: (body['expiresInSeconds'] as num?)?.toInt() ?? 300),
      ),
      resendAvailableAt: now.add(
        Duration(seconds: (body['resendAfterSeconds'] as num?)?.toInt() ?? 30),
      ),
    );
  }

  static PhoneChangeStage? _stage(Object? value) => switch (value) {
    'currentNumber' => PhoneChangeStage.currentNumber,
    'newNumber' => PhoneChangeStage.newNumber,
    _ => null,
  };

  @override
  Future<PhoneChangeStep> beginPhoneChange(String newPhone) async {
    final body = await _post('/account/phone-change', {'newPhone': newPhone});
    final stage = _stage(body['stage']);
    if (stage == null) throw const AccountApiException(AccountError.failed);
    return PhoneChangeStep(stage: stage, challenge: _challenge(body));
  }

  @override
  Future<PhoneChangeProgress> verifyPhoneChange({
    required String challengeId,
    required String otp,
  }) async {
    final body = await _post('/account/phone-change/verify', {
      'challengeId': challengeId,
      'code': otp,
    });
    final phone = body['phone'];
    if (phone is String && RegExp(r'^\+91\d{10}$').hasMatch(phone)) {
      return PhoneChangeProgress.done(phone.substring(3));
    }
    final stage = _stage(body['stage']);
    if (stage == null) throw const AccountApiException(AccountError.failed);
    return PhoneChangeProgress.next(
      PhoneChangeStep(stage: stage, challenge: _challenge(body)),
    );
  }

  @override
  Future<OtpChallenge> resendOtp(String challengeId) async => _challenge(
    await _post('/account/otp/resend', {'challengeId': challengeId}),
  );

  @override
  Future<OtpChallenge> startDeletionVerification() async =>
      _challenge(await _post('/account/deletion/otp'));

  @override
  Future<String> verifyDeletionOtp({
    required String challengeId,
    required String otp,
  }) async {
    final body = await _post('/account/deletion/verify', {
      'challengeId': challengeId,
      'code': otp,
    });
    final token = body['reauthToken'];
    if (token is! String) throw const AccountApiException(AccountError.failed);
    return token;
  }

  @override
  Future<DeletionReceipt> requestDeletion({required String reauthToken}) async {
    final body = await _post('/account/deletion', {'reauthToken': reauthToken});
    final ref = body['reference'];
    return DeletionReceipt(
      status: body['status'] == 'completed'
          ? DeletionStatus.completed
          : DeletionStatus.received,
      reference: ref is String ? ref : null,
    );
  }
}
