import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'app_store_billing.dart';
import 'store_billing.dart';

/// The gateway for this device, or null where no store billing is wired up
/// (Google Play on Android and the App Store on iOS).
StoreBillingGateway? deviceStoreBilling() {
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => PlayBillingGateway(),
    TargetPlatform.iOS => AppStoreGateway(),
    _ => null,
  };
}

/// Google Play Billing through the official `in_app_purchase` plugin. Plans are
/// bought as consumable one-time products: the app consumes one only after the
/// server has confirmed it, which is what lets the same plan be bought again.
class PlayBillingGateway implements StoreBillingGateway {
  PlayBillingGateway({InAppPurchase? iap})
    : _iap = iap ?? InAppPurchase.instance;

  static const _platform = 'google_play';
  final InAppPurchase _iap;

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  StoreReceipt _receipt(PurchaseDetails p) => StoreReceipt(
    platform: _platform,
    productId: p.productID,
    token: p.verificationData.serverVerificationData,
  );

  @override
  Future<StoreReceipt> buy(String productId) async {
    if (!await _iap.isAvailable()) {
      throw const StoreBillingException(StoreBillingFailure.unavailable);
    }
    final found = await _iap.queryProductDetails({productId});
    if (found.productDetails.isEmpty) {
      throw const StoreBillingException(StoreBillingFailure.unavailable);
    }
    final done = Completer<StoreReceipt>();
    done.future.ignore();
    final sub = _iap.purchaseStream.listen((updates) {
      for (final p in updates) {
        if (p.productID != productId || done.isCompleted) continue;
        switch (p.status) {
          case PurchaseStatus.purchased:
            done.complete(_receipt(p));
          case PurchaseStatus.pending:
            // The user may finish paying later; Restore picks it up then.
            done.completeError(
              const StoreBillingException(StoreBillingFailure.pending),
            );
          case PurchaseStatus.canceled:
            done.completeError(
              const StoreBillingException(StoreBillingFailure.cancelled),
            );
          case PurchaseStatus.error:
            done.completeError(
              const StoreBillingException(StoreBillingFailure.failed),
            );
          case PurchaseStatus.restored:
            break;
        }
      }
    });
    try {
      final started = await _iap.buyConsumable(
        purchaseParam: PurchaseParam(
          productDetails: found.productDetails.first,
        ),
        autoConsume: false,
      );
      if (!started) {
        throw const StoreBillingException(StoreBillingFailure.failed);
      }
      return await done.future;
    } finally {
      await sub.cancel();
    }
  }

  @override
  Future<void> finish(StoreReceipt receipt) async {
    final android = _iap
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
    final held = await android.queryPastPurchases();
    for (final p in held.pastPurchases) {
      if (p.verificationData.serverVerificationData == receipt.token) {
        await android.consumePurchase(p);
        return;
      }
    }
  }

  @override
  Future<List<StoreReceipt>> unfinished() async {
    if (!await _iap.isAvailable()) return const [];
    final android = _iap
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
    final held = await android.queryPastPurchases();
    return [
      for (final p in held.pastPurchases)
        if (p.status != PurchaseStatus.pending) _receipt(p),
    ];
  }
}
