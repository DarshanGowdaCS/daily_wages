import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'account_api.dart';
import 'request_flow.dart' show newIdempotencyKey;

/// What the server says about this business. Only [active] grants access to
/// worker numbers, and the server re-checks that on every contact request.
enum SubscriptionState {
  active,
  expired,
  notSubscribed,
  cancelled,
  paymentPending,
}

/// A snapshot of the server's answer. Never saved on the device.
class SubscriptionInfo {
  const SubscriptionInfo(
    this.state, {
    this.planName,
    this.expiresAt,
    this.contactsRemaining,
  });

  static const none = SubscriptionInfo(SubscriptionState.notSubscribed);

  final SubscriptionState state;
  final String? planName;
  final DateTime? expiresAt;

  /// Null means no limit.
  final int? contactsRemaining;

  bool get isActive => state == SubscriptionState.active;
}

/// A plan exactly as the server offers it; nothing here is built into the app.
class SubscriptionPlan {
  const SubscriptionPlan({
    required this.id,
    required this.name,
    required this.priceInr,
    required this.durationDays,
    this.benefits = const [],
    this.contactLimit,
    this.recommended = false,
  });

  final String id;
  final String name;

  /// Whole rupees.
  final int priceInr;
  final int durationDays;
  final List<String> benefits;

  /// Worker contacts allowed per plan period; null means no limit.
  final int? contactLimit;
  final bool recommended;
}

enum PaymentStatus { pending, paid, failed, cancelled }

/// A purchase the server has created and is waiting to see paid.
class PurchaseOrder {
  const PurchaseOrder({required this.id, this.checkoutUrl});

  final String id;

  /// The payment provider's page; null when there is nothing to open (demo).
  final Uri? checkoutUrl;
}

/// What the app needs from the backend for subscriptions. Implementations
/// must authenticate every call, and the server alone decides when a payment
/// counts: [purchaseStatus] may only report [PaymentStatus.paid] after the
/// provider has confirmed the payment to the server.
abstract class SubscriptionApi {
  Future<SubscriptionInfo> status();

  Future<List<SubscriptionPlan>> plans();

  /// Repeating a call with the same [idempotencyKey] returns the same order.
  Future<PurchaseOrder> startPurchase(
    String planId, {
    required String idempotencyKey,
  });

  Future<PaymentStatus> purchaseStatus(String orderId);
}

/// In-memory stand-in for the backend, used when no API is configured. The
/// "payment" succeeds on the first status check and no money moves.
class DemoSubscriptionApi implements SubscriptionApi {
  DemoSubscriptionApi({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const demoPlans = [
    SubscriptionPlan(
      id: 'monthly',
      name: 'Monthly',
      priceInr: 199,
      durationDays: 30,
      benefits: ['Worker phone numbers'],
    ),
    SubscriptionPlan(
      id: 'quarterly',
      name: 'Quarterly',
      priceInr: 499,
      durationDays: 90,
      benefits: ['Worker phone numbers', 'Best value'],
      recommended: true,
    ),
    SubscriptionPlan(
      id: 'yearly',
      name: 'Yearly',
      priceInr: 1499,
      durationDays: 365,
      benefits: ['Worker phone numbers'],
    ),
  ];

  final DateTime Function() _clock;
  final _orders = <String, SubscriptionPlan>{};
  SubscriptionPlan? _plan;
  DateTime? _expiresAt;

  bool get hasAccess {
    final expiry = _expiresAt;
    return expiry != null && _clock().isBefore(expiry);
  }

  /// Switches a plan on, extending the current one while it is still running.
  void grant(SubscriptionPlan plan) {
    final from = hasAccess ? _expiresAt! : _clock();
    _expiresAt = from.add(Duration(days: plan.durationDays));
    _plan = plan;
  }

  @override
  Future<SubscriptionInfo> status() async {
    final expiry = _expiresAt;
    if (expiry == null) return SubscriptionInfo.none;
    return SubscriptionInfo(
      hasAccess ? SubscriptionState.active : SubscriptionState.expired,
      planName: _plan?.name,
      expiresAt: expiry,
    );
  }

  @override
  Future<List<SubscriptionPlan>> plans() async => demoPlans;

  @override
  Future<PurchaseOrder> startPurchase(
    String planId, {
    required String idempotencyKey,
  }) async {
    final plan = demoPlans.firstWhere(
      (p) => p.id == planId,
      orElse: () => throw const AccountApiException(AccountError.gone),
    );
    final id = 'demo-${_orders.length + 1}';
    _orders[id] = plan;
    return PurchaseOrder(id: id);
  }

  @override
  Future<PaymentStatus> purchaseStatus(String orderId) async {
    final plan = _orders.remove(orderId);
    if (plan == null) return PaymentStatus.paid;
    grant(plan);
    return PaymentStatus.paid;
  }
}

/// Opens the provider's checkout outside the app; replaceable in tests.
class PaymentLauncher {
  Future<bool> open(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);
}

PaymentLauncher paymentLauncher = PaymentLauncher();

enum PurchasePhase {
  idle,

  /// Creating the order and opening checkout.
  starting,

  /// Checkout is open; asking the server whether it has been paid.
  awaitingPayment,

  /// The server confirmed the payment and switched the plan on.
  activated,

  /// The server reported the payment failed, or checkout could not start.
  failed,

  /// The user closed checkout, or the server reported it cancelled.
  cancelled,

  /// The server could not be asked, or has not answered in time.
  unconfirmed,
}

/// One plan purchase. The plan only counts once the server says it is paid;
/// nothing the checkout page reports back to the app is trusted.
class PurchaseController extends ChangeNotifier {
  PurchaseController({
    required this.api,
    this.launcher,
    this.pollEvery = const Duration(seconds: 3),
    this.waitFor = const Duration(minutes: 5),
    DateTime Function()? clock,
    String Function()? newKey,
  }) : _clock = clock ?? DateTime.now,
       _newKey = newKey ?? newIdempotencyKey;

  final SubscriptionApi api;
  final PaymentLauncher? launcher;
  final Duration pollEvery;
  final Duration waitFor;
  final DateTime Function() _clock;
  final String Function() _newKey;

  PurchasePhase _phase = PurchasePhase.idle;
  AccountError? _error;
  String? _orderId;
  DateTime? _deadline;
  Timer? _timer;
  bool _checking = false;
  bool _disposed = false;

  PurchasePhase get phase => _phase;

  /// Why the purchase is [PurchasePhase.failed] or [PurchasePhase.unconfirmed]
  /// when it is a connection or session problem; null for a refused payment.
  AccountError? get error => _error;

  bool get busy =>
      _phase == PurchasePhase.starting ||
      _phase == PurchasePhase.awaitingPayment;

  void _set(PurchasePhase phase, [AccountError? error]) {
    if (_disposed) return;
    _phase = phase;
    _error = error;
    notifyListeners();
  }

  Future<void> start(SubscriptionPlan plan) async {
    if (busy) return;
    _timer?.cancel();
    _orderId = null;
    _set(PurchasePhase.starting);
    try {
      final order = await api.startPurchase(plan.id, idempotencyKey: _newKey());
      if (_disposed) return;
      final url = order.checkoutUrl;
      if (url != null && !await (launcher ?? paymentLauncher).open(url)) {
        _set(PurchasePhase.failed);
        return;
      }
      if (_disposed) return;
      _orderId = order.id;
      _deadline = _clock().add(waitFor);
      _set(PurchasePhase.awaitingPayment);
      _schedule();
      // Nothing to open means nothing to wait for before asking.
      if (url == null) await check();
    } on AccountApiException catch (e) {
      _set(PurchasePhase.failed, e.error);
    }
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(pollEvery, check);
  }

  /// Asks the server now; also used when the app comes back from checkout.
  Future<void> check() async {
    final id = _orderId;
    if (id == null || _checking || _disposed) return;
    if (_phase != PurchasePhase.awaitingPayment &&
        _phase != PurchasePhase.unconfirmed) {
      return;
    }
    _checking = true;
    _timer?.cancel();
    try {
      final status = await api.purchaseStatus(id);
      if (_disposed || id != _orderId) return;
      switch (status) {
        case PaymentStatus.paid:
          _set(PurchasePhase.activated);
        case PaymentStatus.failed:
          _set(PurchasePhase.failed);
        case PaymentStatus.cancelled:
          _set(PurchasePhase.cancelled);
        case PaymentStatus.pending:
          if (_clock().isBefore(_deadline!)) {
            _set(PurchasePhase.awaitingPayment);
            _schedule();
          } else {
            _set(PurchasePhase.unconfirmed);
          }
      }
    } on AccountApiException catch (e) {
      if (_disposed || id != _orderId) return;
      _set(
        e.error == AccountError.sessionExpired
            ? PurchasePhase.failed
            : PurchasePhase.unconfirmed,
        e.error,
      );
    } finally {
      _checking = false;
    }
  }

  /// The user gave up waiting. If the payment still goes through, the next
  /// status refresh will show the plan.
  void stopWaiting() {
    _timer?.cancel();
    _orderId = null;
    _set(PurchasePhase.cancelled);
  }

  void reset() {
    if (busy) return;
    _set(PurchasePhase.idle);
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
