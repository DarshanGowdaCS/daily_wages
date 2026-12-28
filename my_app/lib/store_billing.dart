/// What the store handed back for a purchase. It proves nothing by itself: the
/// server asks the store to confirm it before any plan starts.
class StoreReceipt {
  const StoreReceipt({
    required this.platform,
    required this.productId,
    required this.token,
  });

  /// `google_play` or `app_store`, the names the server uses.
  final String platform;
  final String productId;
  final String token;
}

enum StoreBillingFailure { cancelled, pending, unavailable, failed }

class StoreBillingException implements Exception {
  const StoreBillingException(this.failure);

  final StoreBillingFailure failure;

  @override
  String toString() => 'StoreBillingException($failure)';
}

/// The device's store, seen from the purchase flow. The real one talks to
/// Google Play; tests use a fake.
abstract class StoreBillingGateway {
  /// False when the store cannot be used on this device right now.
  Future<bool> isAvailable();

  /// Shows the store's purchase sheet and returns the receipt once the store
  /// reports the product bought. Throws [StoreBillingException] otherwise.
  Future<StoreReceipt> buy(String productId);

  /// Tells the store the purchase has been delivered, so the same product can
  /// be bought again. Call it only after the server confirmed the receipt.
  Future<void> finish(StoreReceipt receipt);

  /// Purchases the store still holds as bought but not yet finished, for
  /// example after the app was closed before the server confirmed them.
  Future<List<StoreReceipt>> unfinished();
}
