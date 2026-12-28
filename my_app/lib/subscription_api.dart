import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'account_api.dart';
import 'request_flow.dart' show newIdempotencyKey;
import 'store_billing.dart';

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
    this.daysRemaining,
    this.contactsUsed,
  });

  static const none = SubscriptionInfo(SubscriptionState.notSubscribed);

  final SubscriptionState state;
  final String? planName;
  final DateTime? expiresAt;

  /// Null means no limit.
  final int? contactsRemaining;
  final int? daysRemaining;
  final int? contactsUsed;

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

enum PaymentStatus {
  pending,
  paid,
  failed,
  cancelled,
  refunded;

  /// The server's wider vocabulary folded into what the purchase screen needs.
  /// Money that was collected and only partly returned still counts as paid.
  static PaymentStatus fromServer(Object? value) => switch (value) {
    'paid' || 'partially_refunded' => PaymentStatus.paid,
    'failed' => PaymentStatus.failed,
    'cancelled' => PaymentStatus.cancelled,
    'refunded' => PaymentStatus.refunded,
    _ => PaymentStatus.pending,
  };
}

/// One payment as listed in Payment History. [status] is the server's word,
/// for example `paid`, `pending`, `failed` or `partially_refunded`.
class PaymentRecord {
  const PaymentRecord({
    required this.id,
    required this.planName,
    required this.amountInr,
    required this.status,
    this.createdAt,
    this.refundedAmountInr = 0,
  });

  final String id;
  final String planName;
  final int amountInr;
  final String status;
  final DateTime? createdAt;
  final int refundedAmountInr;
}

/// One plan period, current or past.
class SubscriptionPeriod {
  const SubscriptionPeriod({
    required this.id,
    required this.planName,
    required this.status,
    this.startsAt,
    this.expiresAt,
    this.contactsUsed,
    this.contactsLimit,
  });

  final String id;
  final String planName;

  /// `active`, `pending`, `expired`, `cancelled`, `revoked` or `refunded`.
  final String status;
  final DateTime? startsAt;
  final DateTime? expiresAt;
  final int? contactsUsed;

  /// Null means no limit.
  final int? contactsLimit;
}

/// A purchase the server has created and is waiting to see paid.
class PurchaseOrder {
  const PurchaseOrder({required this.id, this.checkoutUrl, this.productId});

  final String id;

  /// The payment provider's page; null when there is nothing to open (demo).
  final Uri? checkoutUrl;

  /// Set when the plan is bought in the device's store instead: the store
  /// product to buy. The server confirms the receipt with the store.
  final String? productId;
}

/// What the server did with a purchase the store still held.
enum RestoreResult {
  /// A plan was switched on now.
  restored,

  /// The server already had it; the store can finish it.
  known,

  /// The server does not accept it; leave it in the store.
  none,
}

/// One entry in the in-app inbox. The server sends a [kind] and [data]; the
/// text is written by the app so it follows the chosen language.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.createdAt,
    this.data = const {},
    this.read = false,
  });

  final String id;
  final String kind;
  final DateTime? createdAt;
  final Map<String, Object?> data;
  final bool read;
}

class Inbox {
  const Inbox({this.items = const [], this.unread = 0});

  static const empty = Inbox();

  /// Newest first.
  final List<AppNotification> items;
  final int unread;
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

  /// Newest first.
  Future<List<PaymentRecord>> paymentHistory();

  /// Newest first.
  Future<List<SubscriptionPeriod>> subscriptionHistory();

  /// Sends a store receipt for an order. [PaymentStatus.paid] only when the
  /// server confirmed it with the store; a refused receipt is
  /// [PaymentStatus.failed].
  Future<PaymentStatus> submitStoreReceipt(
    String orderId,
    StoreReceipt receipt,
  );

  /// Asks the server to apply a purchase the store still holds.
  Future<RestoreResult> restoreStorePurchase(StoreReceipt receipt);

  Future<Inbox> notifications();

  /// Marks everything in the inbox as read.
  Future<void> markNotificationsRead();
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
  final _payments = <PaymentRecord>[];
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
    _payments.insert(
      0,
      PaymentRecord(
        id: 'demo-pay-${_payments.length + 1}',
        planName: plan.name,
        amountInr: plan.priceInr,
        status: 'paid',
        createdAt: _clock(),
      ),
    );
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

  @override
  Future<List<PaymentRecord>> paymentHistory() async => [..._payments];

  @override
  Future<List<SubscriptionPeriod>> subscriptionHistory() async {
    final expiry = _expiresAt;
    final plan = _plan;
    if (expiry == null || plan == null) return const [];
    return [
      SubscriptionPeriod(
        id: 'demo-sub',
        planName: plan.name,
        status: hasAccess ? 'active' : 'expired',
        expiresAt: expiry,
      ),
    ];
  }

  @override
  Future<PaymentStatus> submitStoreReceipt(
    String orderId,
    StoreReceipt receipt,
  ) async => throw const AccountApiException(AccountError.unavailable);

  @override
  Future<RestoreResult> restoreStorePurchase(StoreReceipt receipt) async =>
      RestoreResult.none;

  @override
  Future<Inbox> notifications() async => Inbox.empty;

  @override
  Future<void> markNotificationsRead() async {}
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
    this.store,
    this.pollEvery = const Duration(seconds: 3),
    this.waitFor = const Duration(minutes: 5),
    DateTime Function()? clock,
    String Function()? newKey,
  }) : _clock = clock ?? DateTime.now,
       _newKey = newKey ?? newIdempotencyKey;

  final SubscriptionApi api;
  final PaymentLauncher? launcher;

  /// The device's store, for plans bought there instead of on a payment page.
  final StoreBillingGateway? store;
  final Duration pollEvery;
  final Duration waitFor;
  final DateTime Function() _clock;
  final String Function() _newKey;

  PurchasePhase _phase = PurchasePhase.idle;
  AccountError? _error;
  String? _orderId;
  StoreReceipt? _receipt;
  bool _inStore = false;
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
    _receipt = null;
    _inStore = false;
    _set(PurchasePhase.starting);
    try {
      final order = await api.startPurchase(plan.id, idempotencyKey: _newKey());
      if (_disposed) return;
      final url = order.checkoutUrl;
      final product = order.productId;
      if (url == null && product != null) {
        await _buyInStore(order.id, product);
        return;
      }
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

  // The store sheet, then the receipt to the server. Only the server's answer
  // switches the plan on, and only then is the purchase finished in the store.
  Future<void> _buyInStore(String orderId, String productId) async {
    final gateway = store;
    if (gateway == null) {
      _set(PurchasePhase.failed, AccountError.unavailable);
      return;
    }
    _orderId = orderId;
    _inStore = true;
    _deadline = _clock().add(waitFor);
    _set(PurchasePhase.awaitingPayment);
    try {
      _receipt = await gateway.buy(productId);
    } on StoreBillingException catch (e) {
      if (_disposed) return;
      switch (e.failure) {
        case StoreBillingFailure.cancelled:
          _set(PurchasePhase.cancelled);
        case StoreBillingFailure.pending:
          _set(PurchasePhase.unconfirmed);
        case StoreBillingFailure.unavailable:
          _set(PurchasePhase.failed, AccountError.unavailable);
        case StoreBillingFailure.failed:
          _set(PurchasePhase.failed);
      }
      return;
    }
    if (_disposed) return;
    await _submitReceipt();
  }

  Future<void> _submitReceipt() async {
    final id = _orderId;
    final receipt = _receipt;
    if (id == null || receipt == null || _checking) return;
    _checking = true;
    try {
      final status = await api.submitStoreReceipt(id, receipt);
      if (_disposed || id != _orderId) return;
      if (status == PaymentStatus.paid) {
        _set(PurchasePhase.activated);
        try {
          await store?.finish(receipt);
        } on Object {
          // The plan is already on; Restore finishes it later.
        }
      } else {
        _set(PurchasePhase.failed);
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

  /// Asks the server now; also used when the app comes back from checkout.
  Future<void> check() async {
    final id = _orderId;
    if (id == null || _checking || _disposed) return;
    if (_phase != PurchasePhase.awaitingPayment &&
        _phase != PurchasePhase.unconfirmed) {
      return;
    }
    // A store purchase that the server could not confirm yet is sent again.
    // While the store sheet is still open there is nothing to ask the server.
    if (_inStore && _receipt == null) return;
    if (_receipt != null) {
      _set(PurchasePhase.awaitingPayment);
      await _submitReceipt();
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
        case PaymentStatus.refunded:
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
    _receipt = null;
    _inStore = false;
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
