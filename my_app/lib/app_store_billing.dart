import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';

import 'store_billing.dart';

/// App Store billing through the official `in_app_purchase` plugin. Plans are
/// consumable one-time products: a purchase is completed with the App Store only
/// after the server has confirmed it, so the same plan can be bought again and a
/// purchase the server never saw is delivered again by the App Store.
class AppStoreGateway implements StoreBillingGateway {
  AppStoreGateway({
    InAppPurchase? iap,
    this.settle = const Duration(milliseconds: 800),
  }) : _iap = iap ?? InAppPurchase.instance;

  static const _platform = 'app_store';
  final InAppPurchase _iap;

  /// How long [unfinished] waits, the first time, for the App Store to hand over
  /// purchases it has been holding since an earlier run.
  final Duration settle;

  final Map<String, PurchaseDetails> _held = {};
  final Map<String, Completer<StoreReceipt>> _waiting = {};
  StreamSubscription<List<PurchaseDetails>>? _watch;
  bool _settled = false;

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  // The App Store reports unfinished transactions on the stream, so it is
  // listened to for as long as the gateway lives.
  void _listen() {
    _watch ??= _iap.purchaseStream.listen(_onUpdates, onError: (Object _) {});
  }

  StoreReceipt _receipt(PurchaseDetails p) => StoreReceipt(
    platform: _platform,
    productId: p.productID,
    // The App Store Server API looks a transaction up by its id.
    token: p.purchaseID ?? '',
  );

  void _onUpdates(List<PurchaseDetails> updates) {
    for (final p in updates) {
      final waiter = _waiting[p.productID];
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (p.purchaseID == null || p.purchaseID!.isEmpty) break;
          _held[p.purchaseID!] = p;
          if (p.status == PurchaseStatus.purchased &&
              waiter != null &&
              !waiter.isCompleted) {
            waiter.complete(_receipt(p));
          }
        case PurchaseStatus.pending:
          // Waiting for approval (Ask to Buy); Restore picks it up afterwards.
          if (waiter != null && !waiter.isCompleted) {
            waiter.completeError(
              const StoreBillingException(StoreBillingFailure.pending),
            );
          }
        case PurchaseStatus.canceled:
          if (waiter != null && !waiter.isCompleted) {
            waiter.completeError(
              const StoreBillingException(StoreBillingFailure.cancelled),
            );
          }
        case PurchaseStatus.error:
          if (waiter != null && !waiter.isCompleted) {
            waiter.completeError(
              const StoreBillingException(StoreBillingFailure.failed),
            );
          }
          // A failed transaction stays in the queue until it is completed.
          if (p.pendingCompletePurchase) {
            unawaited(_iap.completePurchase(p).catchError((Object _) {}));
          }
      }
    }
  }

  @override
  Future<StoreReceipt> buy(String productId) async {
    if (!await _iap.isAvailable()) {
      throw const StoreBillingException(StoreBillingFailure.unavailable);
    }
    final found = await _iap.queryProductDetails({productId});
    if (found.productDetails.isEmpty) {
      throw const StoreBillingException(StoreBillingFailure.unavailable);
    }
    _listen();
    final done = Completer<StoreReceipt>();
    done.future.ignore();
    _waiting[productId] = done;
    try {
      final started = await _iap.buyConsumable(
        purchaseParam: PurchaseParam(
          productDetails: found.productDetails.first,
        ),
      );
      if (!started) {
        throw const StoreBillingException(StoreBillingFailure.failed);
      }
      return await done.future;
    } finally {
      if (identical(_waiting[productId], done)) _waiting.remove(productId);
    }
  }

  @override
  Future<void> finish(StoreReceipt receipt) async {
    final held = _held.remove(receipt.token);
    if (held != null && held.pendingCompletePurchase) {
      await _iap.completePurchase(held);
    }
  }

  @override
  Future<List<StoreReceipt>> unfinished() async {
    if (!await _iap.isAvailable()) return const [];
    _listen();
    if (!_settled) {
      _settled = true;
      await Future<void>.delayed(settle);
    }
    return [
      for (final p in _held.values)
        if (p.status != PurchaseStatus.pending) _receipt(p),
    ];
  }

  Future<void> dispose() async {
    await _watch?.cancel();
    _watch = null;
  }
}
