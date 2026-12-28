import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:zludo/app_store_billing.dart';
import 'package:zludo/store_billing.dart';

class _FakeIap implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();
  bool available = true;
  bool known = true;
  bool starts = true;
  final completed = <String>[];
  void Function()? onBuy;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async =>
      ProductDetailsResponse(
        productDetails: known
            ? [
                for (final id in ids)
                  ProductDetails(
                    id: id,
                    title: 't',
                    description: 'd',
                    price: '99',
                    rawPrice: 99,
                    currencyCode: 'INR',
                  ),
              ]
            : const [],
        notFoundIDs: const [],
      );

  @override
  Future<bool> buyConsumable({
    required PurchaseParam purchaseParam,
    bool autoConsume = true,
  }) async {
    onBuy?.call();
    return starts;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed.add(purchase.purchaseID ?? '');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PurchaseDetails _details(
  PurchaseStatus status, {
  String? id = 'T-1',
  String product = 'zludo_ap',
}) {
  final d = PurchaseDetails(
    purchaseID: id,
    productID: product,
    verificationData: PurchaseVerificationData(
      localVerificationData: 'local',
      serverVerificationData: 'jws',
      source: 'app_store',
    ),
    transactionDate: null,
    status: status,
  );
  d.pendingCompletePurchase = status != PurchaseStatus.pending;
  return d;
}

void main() {
  late _FakeIap iap;
  late AppStoreGateway gateway;

  setUp(() {
    iap = _FakeIap();
    gateway = AppStoreGateway(iap: iap, settle: Duration.zero);
  });
  tearDown(() async {
    await gateway.dispose();
    await iap.updates.close();
  });

  Future<StoreReceipt> buying(PurchaseStatus status) {
    iap.onBuy = () =>
        scheduleMicrotask(() => iap.updates.add([_details(status)]));
    return gateway.buy('zludo_ap');
  }

  test(
    'a purchase gives the transaction id, completed only once finished',
    () async {
      final receipt = await buying(PurchaseStatus.purchased);
      expect(receipt.platform, 'app_store');
      expect(receipt.productId, 'zludo_ap');
      expect(receipt.token, 'T-1');
      expect(iap.completed, isEmpty);
      await gateway.finish(receipt);
      expect(iap.completed, ['T-1']);
      await gateway.finish(receipt);
      expect(iap.completed, ['T-1']);
    },
  );

  test(
    'cancelled, pending and failed purchases are reported as such',
    () async {
      await expectLater(
        buying(PurchaseStatus.canceled),
        throwsA(
          isA<StoreBillingException>().having(
            (e) => e.failure,
            'failure',
            StoreBillingFailure.cancelled,
          ),
        ),
      );
      await expectLater(
        buying(PurchaseStatus.pending),
        throwsA(
          isA<StoreBillingException>().having(
            (e) => e.failure,
            'failure',
            StoreBillingFailure.pending,
          ),
        ),
      );
      await expectLater(
        buying(PurchaseStatus.error),
        throwsA(
          isA<StoreBillingException>().having(
            (e) => e.failure,
            'failure',
            StoreBillingFailure.failed,
          ),
        ),
      );
      // The failed transaction is cleared so it does not stay in the queue.
      await Future<void>.delayed(Duration.zero);
      expect(iap.completed, ['T-1']);
    },
  );

  test('an unavailable store or unknown product is unavailable', () async {
    iap.available = false;
    await expectLater(
      gateway.buy('zludo_ap'),
      throwsA(
        isA<StoreBillingException>().having(
          (e) => e.failure,
          'failure',
          StoreBillingFailure.unavailable,
        ),
      ),
    );
    iap.available = true;
    iap.known = false;
    await expectLater(
      gateway.buy('zludo_ap'),
      throwsA(isA<StoreBillingException>()),
    );
    iap.known = true;
    iap.starts = false;
    await expectLater(
      gateway.buy('zludo_ap'),
      throwsA(
        isA<StoreBillingException>().having(
          (e) => e.failure,
          'failure',
          StoreBillingFailure.failed,
        ),
      ),
    );
  });

  test(
    'purchases the App Store re-delivers are offered to Restore until finished',
    () async {
      final first = await gateway.unfinished();
      expect(first, isEmpty);
      iap.updates.add([
        _details(PurchaseStatus.purchased, id: 'T-7'),
        _details(PurchaseStatus.pending, id: 'T-8'),
      ]);
      await Future<void>.delayed(Duration.zero);
      final held = await gateway.unfinished();
      expect(held.map((r) => r.token), ['T-7']);
      await gateway.finish(held.single);
      expect(iap.completed, ['T-7']);
      expect(await gateway.unfinished(), isEmpty);
    },
  );

  test('an unavailable store has nothing to restore', () async {
    iap.available = false;
    expect(await gateway.unfinished(), isEmpty);
  });
}
