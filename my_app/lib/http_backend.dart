import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'account_api.dart';
import 'contact_access.dart';
import 'job_request.dart';
import 'models.dart';
import 'store_billing.dart';
import 'subscription_api.dart';
import 'worker_directory.dart';

/// Minimal JSON-over-HTTPS client for the Zludo backend. Every failure is
/// reported as an [AccountApiException]; bodies are never put in it.
class BackendClient {
  BackendClient({
    required String baseUrl,
    required this.bearerToken,
    HttpClient Function()? httpClient,
    this.timeout = const Duration(seconds: 15),
  }) : baseUri = _checkedBase(baseUrl),
       _newClient = httpClient ?? HttpClient.new;

  final Uri baseUri;

  /// The signed-in user's session token; null sends no Authorization header.
  final Future<String?> Function() bearerToken;
  final Duration timeout;
  final HttpClient Function() _newClient;

  // Plain HTTP would expose sessions and worker data on the network.
  static Uri _checkedBase(String url) {
    final uri = Uri.parse(url);
    final local = uri.host == 'localhost' || uri.host == '127.0.0.1';
    if (uri.scheme != 'https' && !(uri.scheme == 'http' && local)) {
      throw ArgumentError('API base URL must use https.');
    }
    return uri;
  }

  Uri _uri(String path) => baseUri.replace(
    path: '${baseUri.path.replaceAll(RegExp(r'/$'), '')}$path',
  );

  /// A server path such as `/photos/<id>` as a full link.
  String absoluteUrl(String path) => _uri(path).toString();

  Future<void> _prepare(
    HttpClientRequest request,
    String accept,
    Map<String, String>? headers,
  ) async {
    request.headers.set(HttpHeaders.acceptHeader, accept);
    final token = await bearerToken();
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    headers?.forEach(request.headers.set);
  }

  Future<({int status, Object? body})> send(
    String method,
    String path, {
    Object? json,
    List<int>? bytes,
    String? contentType,
    Map<String, String>? headers,
  }) async {
    final client = _newClient()..connectionTimeout = timeout;
    try {
      final request = await client.openUrl(method, _uri(path)).timeout(timeout);
      await _prepare(request, 'application/json', headers);
      if (json != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(json));
      } else if (bytes != null) {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          contentType ?? 'application/octet-stream',
        );
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      Object? body;
      if (text.isNotEmpty) {
        try {
          body = jsonDecode(text);
        } on FormatException {
          throw const AccountApiException(AccountError.failed);
        }
      }
      return (status: response.statusCode, body: body);
    } on AccountApiException {
      rethrow;
    } on SocketException {
      throw const AccountApiException(AccountError.network);
    } on HttpException {
      throw const AccountApiException(AccountError.network);
    } on TimeoutException {
      throw const AccountApiException(AccountError.network);
    } finally {
      client.close(force: true);
    }
  }

  /// Server-sent events: each `data:` line group is decoded as JSON. The
  /// stream ends when the server closes it and errors on a dropped link, a
  /// bad status or [idleTimeout] without any data or heartbeat.
  Stream<Object?> events(
    String path, {
    Duration idleTimeout = const Duration(seconds: 90),
  }) {
    late final StreamController<Object?> controller;
    HttpClient? client;
    StreamSubscription<String>? lines;

    Future<void> run() async {
      final c = client = _newClient()..connectionTimeout = timeout;
      try {
        final request = await c.openUrl('GET', _uri(path)).timeout(timeout);
        await _prepare(request, 'text/event-stream', null);
        final response = await request.close().timeout(timeout);
        if (response.statusCode != 200) {
          throw errorFor(response.statusCode);
        }
        final data = StringBuffer();
        void flush() {
          if (data.isEmpty) return;
          final text = data.toString();
          data.clear();
          try {
            controller.add(jsonDecode(text));
          } on FormatException {
            // A malformed event is skipped; the stream stays open.
          }
        }

        lines = response
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(
              idleTimeout,
              onTimeout: (sink) {
                sink.addError(const AccountApiException(AccountError.network));
                sink.close();
              },
            )
            .listen(
              (line) {
                if (line.isEmpty) {
                  flush();
                } else if (line.startsWith('data:')) {
                  data.write(line.substring(5).trimLeft());
                }
              },
              onError: (Object e) {
                controller.addError(
                  e is AccountApiException
                      ? e
                      : const AccountApiException(AccountError.network),
                );
                controller.close();
              },
              onDone: () {
                flush();
                controller.close();
              },
            );
      } on AccountApiException catch (e) {
        controller.addError(e);
        await controller.close();
      } on Object {
        controller.addError(const AccountApiException(AccountError.network));
        await controller.close();
      }
    }

    controller = StreamController<Object?>(
      onListen: run,
      onCancel: () async {
        await lines?.cancel();
        client?.close(force: true);
      },
    );
    return controller.stream;
  }

  /// Maps a non-2xx status to the error the screens already understand.
  static AccountApiException errorFor(int status) {
    if (status == 401) {
      return const AccountApiException(AccountError.sessionExpired);
    }
    if (status == 404 || status == 409 || status == 410) {
      return const AccountApiException(AccountError.gone);
    }
    if (status == 429) {
      return const AccountApiException(AccountError.rateLimited);
    }
    if (status >= 500) {
      return const AccountApiException(AccountError.unavailable);
    }
    return const AccountApiException(AccountError.failed);
  }
}

/// Real [WorkerDirectory]: `POST /workers/search` and `GET /skills`.
class HttpWorkerDirectory implements WorkerDirectory {
  HttpWorkerDirectory(this.client);

  final BackendClient client;

  @override
  Future<List<Skill>> fetchSkills() async {
    final res = await client.send('GET', '/skills');
    if (res.status != 200) throw BackendClient.errorFor(res.status);
    final body = res.body;
    final ids = (body is Map ? body['skillIds'] : null);
    if (ids is! List) throw const AccountApiException(AccountError.failed);
    final definitions = body is Map ? body['skills'] : null;
    if (definitions is List) {
      final translations = <String, Map<AppLanguage, String>>{};
      final images = <String, String>{};
      for (final definition in definitions) {
        if (definition is! Map || definition['id'] is! String) continue;
        final id = definition['id'] as String;
        if (_skill(id) == null || definition['names'] is! Map) continue;
        final image = definition['imageUrl'];
        if (image is String && image.startsWith('/skill-images/')) {
          images[id] = client.absoluteUrl(image);
        }
        final names = definition['names'] as Map;
        final localized = <AppLanguage, String>{};
        for (final (locale, language) in const [
          ('en', AppLanguage.english),
          ('hi', AppLanguage.hindi),
          ('kn', AppLanguage.kannada),
          ('ta', AppLanguage.tamil),
          ('te', AppLanguage.telugu),
        ]) {
          final value = names[locale];
          if (value is String && value.trim().isNotEmpty) {
            localized[language] = value.trim();
          }
        }
        if (localized.isNotEmpty) translations[id] = localized;
      }
      Skill.applyServerLabels(translations);
      Skill.applyServerImages(images);
    }
    return [for (final id in ids) ?_skill(id)];
  }

  @override
  Future<WorkerPage> searchWorkers(
    WorkerQuery query, {
    String? cursor,
    int pageSize = 10,
  }) async {
    final area = query.area;
    final res = await client.send(
      'POST',
      '/workers/search',
      json: {
        'skillIds': query.skillIds,
        'latitude': area.latitude,
        'longitude': area.longitude,
        'areaName': area.name,
        'radiusKm': query.radiusKm,
        'availableOnly': true,
        'matchMode': 'ANY',
        'cursor': cursor,
        'pageSize': pageSize,
      },
    );
    if (res.status != 200) throw BackendClient.errorFor(res.status);
    final body = res.body;
    if (body is! Map || body['workers'] is! List) {
      throw const AccountApiException(AccountError.failed);
    }
    final next = body['nextCursor'];
    return WorkerPage([
      for (final json in body['workers'] as List)
        if (json is Map<String, Object?>)
          ?parseWorker(json, resolve: client.absoluteUrl),
    ], nextCursor: next is String && next.isNotEmpty ? next : null);
  }

  static Skill? _skill(Object? id) {
    for (final s in Skill.values) {
      if (s.name == id) return s;
    }
    return null;
  }

  /// Null when the entry is unusable; one bad entry never fails the page.
  /// [resolve] turns the server's own `/photos/...` path into a full URL.
  static AvailableWorker? parseWorker(
    Map<String, Object?> json, {
    String Function(String path)? resolve,
  }) {
    final id = json['id'];
    final name = json['name'];
    final distance = json['distanceKm'];
    final ids = json['skillIds'];
    if (id is! int || name is! String || distance is! num || ids is! List) {
      return null;
    }
    final skills = [for (final s in ids) ?_skill(s)];
    if (skills.isEmpty) return null;
    final pos = json['approximatePosition'];
    final lat = pos is Map ? pos['latitude'] : null;
    final lng = pos is Map ? pos['longitude'] : null;
    final avatar = json['avatarUrl'];
    final photo = json['photoUrl'];
    final avatarUrl = avatar is String && avatar.startsWith('https://')
        ? avatar
        : photo is String && photo.startsWith('/photos/') && resolve != null
        ? resolve(photo)
        : null;
    return AvailableWorker(
      id: id,
      name: name,
      skill: skills.first,
      otherSkills: skills.skip(1).toList(),
      distanceKm: distance.toDouble(),
      avatarUrl: avatarUrl,
      availableToday: json['availableToday'] != false,
      allowContact: json['allowContact'] != false,
      approximatePosition: lat is num && lng is num
          ? (latitude: lat.toDouble(), longitude: lng.toDouble())
          : null,
    );
  }
}

/// Real [ContactAccessService]: `POST /workers/{id}/contact`. The server
/// checks login, subscription and the worker's consent, then answers 200
/// `{phoneNumber}`, 402 (subscribe), 403 (worker not sharing) or 404.
class HttpContactAccessService implements ContactAccessService {
  HttpContactAccessService(this.client);

  final BackendClient client;

  @override
  Future<ContactAccessResult> requestContact(int workerId) async {
    final res = await client.send('POST', '/workers/$workerId/contact');
    switch (res.status) {
      case 200:
        final body = res.body;
        final number = body is Map ? body['phoneNumber'] : null;
        if (number is! String || number.isEmpty) {
          throw const AccountApiException(AccountError.failed);
        }
        return ContactAccessResult(ContactAccessStatus.granted, number);
      case 402:
        final body = res.body;
        return ContactAccessResult(
          body is Map && body['error'] == 'limit_reached'
              ? ContactAccessStatus.limitReached
              : ContactAccessStatus.subscriptionRequired,
        );
      case 403:
        return const ContactAccessResult(ContactAccessStatus.workerNotSharing);
      case 404:
        return const ContactAccessResult(ContactAccessStatus.notFound);
      default:
        throw BackendClient.errorFor(res.status);
    }
  }
}

/// Real [SubscriptionApi]: `GET /subscription`, `GET /subscription/plans`,
/// `POST /subscription/purchases`, `GET /subscription/purchases/{id}` and the
/// payment and plan history. Purchases carry `x-platform` so the server can
/// pick the payment route that is allowed on this platform.
class HttpSubscriptionApi implements SubscriptionApi {
  HttpSubscriptionApi(this.client, {String? platform})
    : platform = platform ?? _devicePlatform();

  final BackendClient client;
  final String platform;

  static String _devicePlatform() => Platform.isIOS
      ? 'ios'
      : Platform.isAndroid
      ? 'android'
      : 'web';

  static Map<String, Object?> _map(
    ({int status, Object? body}) res, {
    Set<int> unavailableOn = const {},
  }) {
    if (unavailableOn.contains(res.status)) {
      throw const AccountApiException(AccountError.unavailable);
    }
    if (res.status != 200 && res.status != 201) {
      throw BackendClient.errorFor(res.status);
    }
    final body = res.body;
    if (body is! Map<String, Object?>) {
      throw const AccountApiException(AccountError.failed);
    }
    return body;
  }

  @override
  Future<SubscriptionInfo> status() async {
    final json = _map(await client.send('GET', '/subscription'));
    final state = SubscriptionState.values.asNameMap()[json['state']];
    final expires = json['expiresAt'];
    final left = json['contactsRemaining'];
    final name = json['planName'];
    final days = json['daysRemaining'];
    final used = json['contactsUsed'];
    return SubscriptionInfo(
      state ?? SubscriptionState.notSubscribed,
      planName: name is String ? name : null,
      expiresAt: expires is String ? DateTime.tryParse(expires) : null,
      contactsRemaining: left is int ? left : null,
      daysRemaining: days is int ? days : null,
      contactsUsed: used is int ? used : null,
    );
  }

  @override
  Future<List<PaymentRecord>> paymentHistory() async {
    final list = _map(
      await client.send('GET', '/payments/history'),
    )['payments'];
    if (list is! List) throw const AccountApiException(AccountError.failed);
    return [
      for (final json in list)
        if (json is Map<String, Object?>) ?_payment(json),
    ];
  }

  static PaymentRecord? _payment(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['planName'];
    final amount = json['amountInr'];
    final status = json['status'];
    if (id is! String ||
        name is! String ||
        amount is! int ||
        status is! String) {
      return null;
    }
    final created = json['createdAt'];
    final refunded = json['refundedAmountInr'];
    return PaymentRecord(
      id: id,
      planName: name,
      amountInr: amount,
      status: status,
      createdAt: created is String ? DateTime.tryParse(created) : null,
      refundedAmountInr: refunded is int ? refunded : 0,
    );
  }

  @override
  Future<List<SubscriptionPeriod>> subscriptionHistory() async {
    final list = _map(
      await client.send('GET', '/subscription/history'),
    )['subscriptions'];
    if (list is! List) throw const AccountApiException(AccountError.failed);
    return [
      for (final json in list)
        if (json is Map<String, Object?>) ?_period(json),
    ];
  }

  static SubscriptionPeriod? _period(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['planName'];
    final status = json['status'];
    if ((id is! String && id is! int) || name is! String || status is! String) {
      return null;
    }
    DateTime? date(Object? v) => v is String ? DateTime.tryParse(v) : null;
    final used = json['contactsUsed'];
    final limit = json['contactsLimit'];
    return SubscriptionPeriod(
      id: '$id',
      planName: name,
      status: status,
      startsAt: date(json['startsAt']),
      expiresAt: date(json['expiresAt']),
      contactsUsed: used is int ? used : null,
      contactsLimit: limit is int && limit > 0 ? limit : null,
    );
  }

  @override
  Future<List<SubscriptionPlan>> plans() async {
    final list = _map(await client.send('GET', '/subscription/plans'))['plans'];
    if (list is! List) throw const AccountApiException(AccountError.failed);
    return [
      for (final json in list)
        if (json is Map<String, Object?>) ?parsePlan(json),
    ];
  }

  /// Null when the entry is unusable; one bad plan never hides the others.
  static SubscriptionPlan? parsePlan(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    final price = json['priceInr'];
    final days = json['durationDays'];
    if (id is! String ||
        name is! String ||
        price is! int ||
        price < 0 ||
        days is! int ||
        days <= 0) {
      return null;
    }
    final benefits = json['benefits'];
    final limit = json['contactLimit'];
    return SubscriptionPlan(
      id: id,
      name: name,
      priceInr: price,
      durationDays: days,
      benefits: benefits is List ? [...benefits.whereType<String>()] : const [],
      contactLimit: limit is int && limit > 0 ? limit : null,
      recommended: json['recommended'] == true,
    );
  }

  @override
  Future<PurchaseOrder> startPurchase(
    String planId, {
    required String idempotencyKey,
  }) async {
    final json = _map(
      await client.send(
        'POST',
        '/subscription/purchases',
        headers: {'Idempotency-Key': idempotencyKey, 'x-platform': platform},
        json: {'planId': planId},
      ),
      // The server has no payment route for this platform or provider yet.
      unavailableOn: const {409, 501, 502, 503},
    );
    final id = json['orderId'];
    final url = json['checkoutUrl'];
    final product = json['productId'];
    final checkout = url is String ? Uri.tryParse(url) : null;
    // A store plan has a product to buy and nothing to open.
    if (id is String &&
        url == null &&
        product is String &&
        product.isNotEmpty) {
      return PurchaseOrder(id: id, productId: product);
    }
    if (id is! String || checkout == null || !_safeCheckout(checkout)) {
      throw const AccountApiException(AccountError.failed);
    }
    return PurchaseOrder(id: id, checkoutUrl: checkout);
  }

  // Payment pages must be encrypted; plain HTTP only for a local dev server.
  static bool _safeCheckout(Uri uri) =>
      uri.scheme == 'https' ||
      (uri.scheme == 'http' &&
          (uri.host == 'localhost' || uri.host == '127.0.0.1'));

  @override
  Future<PaymentStatus> purchaseStatus(String orderId) async {
    final json = _map(
      await client.send(
        'GET',
        '/subscription/purchases/${Uri.encodeComponent(orderId)}',
      ),
    );
    return PaymentStatus.fromServer(json['status']);
  }

  static Map<String, Object?> _receiptBody(StoreReceipt r) => {
    'platform': r.platform,
    'productId': r.productId,
    'token': r.token,
  };

  @override
  Future<PaymentStatus> submitStoreReceipt(
    String orderId,
    StoreReceipt receipt,
  ) async {
    final res = await client.send(
      'POST',
      '/subscription/purchases/${Uri.encodeComponent(orderId)}/store-receipt',
      json: _receiptBody(receipt),
    );
    // The store refused the receipt, or it was already used for something else.
    if (res.status == 402 || res.status == 409) return PaymentStatus.failed;
    _map(res, unavailableOn: const {501, 502});
    return PaymentStatus.paid;
  }

  @override
  Future<RestoreResult> restoreStorePurchase(StoreReceipt receipt) async {
    final res = await client.send(
      'POST',
      '/subscription/restore',
      json: _receiptBody(receipt),
    );
    // Nothing to apply, or a receipt the store or server does not accept.
    if (const {402, 404, 409}.contains(res.status)) return RestoreResult.none;
    final json = _map(res, unavailableOn: const {501, 502});
    return json['restored'] == true
        ? RestoreResult.restored
        : RestoreResult.known;
  }

  @override
  Future<Inbox> notifications() => _inbox(client.send('GET', '/notifications'));

  @override
  Future<void> markNotificationsRead() async {
    _map(await client.send('POST', '/notifications/read', json: {}));
  }

  Future<Inbox> _inbox(Future<({int status, Object? body})> request) async {
    final json = _map(await request);
    final list = json['notifications'];
    final unread = json['unread'];
    if (list is! List) throw const AccountApiException(AccountError.failed);
    return Inbox(
      unread: unread is int ? unread : 0,
      items: [
        for (final item in list)
          if (item is Map<String, Object?>) ?_notification(item),
      ],
    );
  }

  static AppNotification? _notification(Map<String, Object?> json) {
    final id = json['id'];
    final kind = json['kind'];
    if (id is! String || kind is! String) return null;
    final at = json['createdAt'];
    final data = json['data'];
    return AppNotification(
      id: id,
      kind: kind,
      createdAt: at is String ? DateTime.tryParse(at) : null,
      data: data is Map<String, Object?> ? data : const {},
      read: json['read'] == true,
    );
  }
}

/// Real [RequestApi]; see [RequestApi] for what the server must enforce.
class HttpRequestApi implements RequestApi {
  HttpRequestApi(this.client);

  final BackendClient client;

  @override
  Future<JobRequest> create({
    required int workerId,
    required Skill skill,
    required SearchArea area,
    required String idempotencyKey,
  }) async => _one(
    await client.send(
      'POST',
      '/requests',
      headers: {'Idempotency-Key': idempotencyKey},
      json: {
        'workerId': workerId,
        'skillId': skill.name,
        'latitude': area.latitude,
        'longitude': area.longitude,
        'areaName': area.name,
      },
    ),
  );

  @override
  Future<JobRequest> get(String id) async =>
      _one(await client.send('GET', '/requests/${Uri.encodeComponent(id)}'));

  @override
  Future<JobRequest> cancel(String id) async => _one(
    await client.send('POST', '/requests/${Uri.encodeComponent(id)}/cancel'),
  );

  @override
  Future<List<JobRequest>> incoming() async {
    final res = await client.send('GET', '/requests/incoming');
    if (res.status != 200) throw BackendClient.errorFor(res.status);
    final list = res.body is Map ? (res.body as Map)['requests'] : null;
    if (list is! List) throw const AccountApiException(AccountError.failed);
    return [
      for (final json in list)
        if (json is Map<String, Object?>) ?parseRequest(json),
    ];
  }

  @override
  Future<JobRequest> respond(String id, {required bool accept}) async => _one(
    await client.send(
      'POST',
      '/requests/${Uri.encodeComponent(id)}/${accept ? 'accept' : 'decline'}',
    ),
  );

  @override
  Stream<JobRequest> watch(String id) =>
      _parsed(client.events('/requests/${Uri.encodeComponent(id)}/events'));

  @override
  Stream<JobRequest> watchIncoming() =>
      _parsed(client.events('/requests/incoming/events'));

  // Transformers, not async*, so cancelling never waits for the next event.
  Stream<JobRequest> _parsed(Stream<Object?> events) => events
      .map((e) => e is Map<String, Object?> ? parseRequest(e) : null)
      .where((r) => r != null)
      .cast<JobRequest>();

  JobRequest _one(({int status, Object? body}) res) {
    if (res.status != 200 && res.status != 201) {
      throw BackendClient.errorFor(res.status);
    }
    final body = res.body;
    final request = body is Map<String, Object?> ? parseRequest(body) : null;
    if (request == null) throw const AccountApiException(AccountError.failed);
    return request;
  }

  /// Null when the entry is unusable, e.g. an unknown status.
  static JobRequest? parseRequest(Map<String, Object?> json) {
    final id = json['id'];
    final workerId = json['workerId'];
    final status = RequestStatus.parse(json['status']);
    final skill = HttpWorkerDirectory._skill(json['skillId']);
    if (id is! String || workerId is! int || status == null || skill == null) {
      return null;
    }
    final seconds = json['expiresInSeconds'];
    String? text(String key) {
      final v = json[key];
      return v is String && v.isNotEmpty ? v : null;
    }

    return JobRequest(
      id: id,
      workerId: workerId,
      skill: skill,
      status: status,
      businessName: text('businessName'),
      areaName: text('areaName'),
      details: text('details'),
      expiresIn: !status.isFinal && seconds is num && seconds > 0
          ? Duration(seconds: seconds.round())
          : null,
    );
  }
}
