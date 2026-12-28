import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zludo/account_api.dart';
import 'package:zludo/store_billing.dart';
import 'package:zludo/subscription_api.dart';

class _Api implements SubscriptionApi {
  final polls = <PaymentStatus>[];
  Object? startError;
  Object? pollError;
  Uri? checkout = Uri.parse('https://pay.example.com/o1');
  String? productId;
  int starts = 0;
  int checks = 0;
  final keys = <String>[];
  final submitted = <StoreReceipt>[];
  final receiptAnswers = <Object>[];

  @override
  Future<PaymentStatus> submitStoreReceipt(
    String orderId,
    StoreReceipt receipt,
  ) async {
    submitted.add(receipt);
    final next = receiptAnswers.isEmpty
        ? PaymentStatus.paid
        : receiptAnswers.removeAt(0);
    if (next is PaymentStatus) return next;
    throw next;
  }

  @override
  Future<RestoreResult> restoreStorePurchase(StoreReceipt receipt) async =>
      RestoreResult.none;

  @override
  Future<Inbox> notifications() async => Inbox.empty;

  @override
  Future<void> markNotificationsRead() async {}

  @override
  Future<SubscriptionInfo> status() async => SubscriptionInfo.none;

  @override
  Future<List<SubscriptionPlan>> plans() async => DemoSubscriptionApi.demoPlans;

  @override
  Future<PurchaseOrder> startPurchase(
    String planId, {
    required String idempotencyKey,
  }) async {
    starts++;
    keys.add(idempotencyKey);
    final error = startError;
    if (error != null) throw error;
    return PurchaseOrder(id: 'o1', checkoutUrl: checkout, productId: productId);
  }

  @override
  Future<PaymentStatus> purchaseStatus(String orderId) async {
    checks++;
    final error = pollError;
    if (error != null) throw error;
    return polls.isEmpty ? PaymentStatus.pending : polls.removeAt(0);
  }

  @override
  Future<List<PaymentRecord>> paymentHistory() async => const [];

  @override
  Future<List<SubscriptionPeriod>> subscriptionHistory() async => const [];
}

class _Launcher extends PaymentLauncher {
  final opened = <Uri>[];
  bool works = true;

  @override
  Future<bool> open(Uri url) async {
    opened.add(url);
    return works;
  }
}

void main() {
  const plan = SubscriptionPlan(
    id: 'm',
    name: 'Monthly',
    priceInr: 199,
    durationDays: 30,
  );
  late _Api api;
  late _Launcher launcher;
  late DateTime now;
  late PurchaseController controller;

  setUp(() {
    api = _Api();
    launcher = _Launcher();
    now = DateTime(2026, 1, 1);
    controller = PurchaseController(
      api: api,
      launcher: launcher,
      pollEvery: const Duration(milliseconds: 10),
      waitFor: const Duration(minutes: 5),
      clock: () => now,
      newKey: () => 'key-${api.starts}',
    );
  });

  tearDown(() => controller.dispose());

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  test('opens checkout and waits; it never activates on its own', () async {
    await controller.start(plan);
    expect(launcher.opened, [Uri.parse('https://pay.example.com/o1')]);
    expect(controller.phase, PurchasePhase.awaitingPayment);
    expect(controller.busy, isTrue);
  });

  test('activates only once the server reports paid', () async {
    api.polls.addAll([PaymentStatus.pending, PaymentStatus.paid]);
    await controller.start(plan);
    await settle();
    expect(api.checks, greaterThanOrEqualTo(2));
    expect(controller.phase, PurchasePhase.activated);
  });

  test('a failed payment is reported', () async {
    api.polls.add(PaymentStatus.failed);
    await controller.start(plan);
    await settle();
    expect(controller.phase, PurchasePhase.failed);
  });

  test('a cancelled payment is reported', () async {
    api.polls.add(PaymentStatus.cancelled);
    await controller.start(plan);
    await settle();
    expect(controller.phase, PurchasePhase.cancelled);
  });

  test(
    'still pending after the wait ends is unconfirmed, not failed',
    () async {
      await controller.start(plan);
      now = now.add(const Duration(minutes: 6));
      await settle();
      expect(controller.phase, PurchasePhase.unconfirmed);
    },
  );

  test(
    'a network error while asking is unconfirmed and can be retried',
    () async {
      api.pollError = const AccountApiException(AccountError.network);
      await controller.start(plan);
      await settle();
      expect(controller.phase, PurchasePhase.unconfirmed);
      expect(controller.error, AccountError.network);

      api
        ..pollError = null
        ..polls.add(PaymentStatus.paid);
      await controller.check();
      expect(controller.phase, PurchasePhase.activated);
    },
  );

  test('an expired session fails the purchase', () async {
    api.pollError = const AccountApiException(AccountError.sessionExpired);
    await controller.start(plan);
    await settle();
    expect(controller.phase, PurchasePhase.failed);
    expect(controller.error, AccountError.sessionExpired);
  });

  test('a start error fails without opening checkout', () async {
    api.startError = const AccountApiException(AccountError.network);
    await controller.start(plan);
    expect(controller.phase, PurchasePhase.failed);
    expect(launcher.opened, isEmpty);
  });

  test('checkout that cannot open is a failure', () async {
    launcher.works = false;
    await controller.start(plan);
    expect(controller.phase, PurchasePhase.failed);
  });

  test('a second tap while busy does not start another purchase', () async {
    await controller.start(plan);
    await controller.start(plan);
    expect(api.starts, 1);
  });

  test('stopping the wait cancels polling', () async {
    await controller.start(plan);
    controller.stopWaiting();
    final before = api.checks;
    await settle();
    expect(controller.phase, PurchasePhase.cancelled);
    expect(api.checks, before);
  });

  test('without a checkout page the server is asked straight away', () async {
    api
      ..checkout = null
      ..polls.add(PaymentStatus.paid);
    await controller.start(plan);
    expect(launcher.opened, isEmpty);
    expect(controller.phase, PurchasePhase.activated);
  });

  group('store purchase', () {
    late _Store store;
    late PurchaseController storeController;

    setUp(() {
      store = _Store();
      api
        ..checkout = null
        ..productId = 'zludo_monthly';
      storeController = PurchaseController(
        api: api,
        store: store,
        launcher: launcher,
        pollEvery: const Duration(milliseconds: 10),
        waitFor: const Duration(minutes: 5),
        clock: () => now,
        newKey: () => 'key-${api.starts}',
      );
    });

    tearDown(() => storeController.dispose());

    test('buys, lets the server confirm, then finishes the purchase', () async {
      await storeController.start(plan);
      expect(store.bought, ['zludo_monthly']);
      expect(api.submitted.single.token, 'tok-1');
      expect(storeController.phase, PurchasePhase.activated);
      expect(store.finished, ['tok-1']);
      expect(launcher.opened, isEmpty);
      expect(api.checks, 0);
    });

    test('the store sheet being cancelled is not a failure', () async {
      store.buyError = const StoreBillingException(
        StoreBillingFailure.cancelled,
      );
      await storeController.start(plan);
      expect(storeController.phase, PurchasePhase.cancelled);
      expect(api.submitted, isEmpty);
    });

    test('a pending store payment waits and is never activated', () async {
      store.buyError = const StoreBillingException(StoreBillingFailure.pending);
      await storeController.start(plan);
      expect(storeController.phase, PurchasePhase.unconfirmed);
      expect(api.submitted, isEmpty);
    });

    test('a store error fails the purchase', () async {
      store.buyError = const StoreBillingException(StoreBillingFailure.failed);
      await storeController.start(plan);
      expect(storeController.phase, PurchasePhase.failed);
    });

    test('a receipt the server refuses fails and is not consumed', () async {
      api.receiptAnswers.add(PaymentStatus.failed);
      await storeController.start(plan);
      expect(storeController.phase, PurchasePhase.failed);
      expect(store.finished, isEmpty);
    });

    test(
      'when the server cannot be reached the receipt is sent again',
      () async {
        api.receiptAnswers.add(const AccountApiException(AccountError.network));
        await storeController.start(plan);
        expect(storeController.phase, PurchasePhase.unconfirmed);
        expect(store.finished, isEmpty);

        await storeController.check();
        expect(api.submitted.length, 2);
        expect(store.bought, hasLength(1));
        expect(storeController.phase, PurchasePhase.activated);
        expect(store.finished, ['tok-1']);
      },
    );

    test('a plan that needs the store fails when there is none', () async {
      final bare = PurchaseController(api: api, launcher: launcher);
      addTearDown(bare.dispose);
      await bare.start(plan);
      expect(bare.phase, PurchasePhase.failed);
      expect(bare.error, AccountError.unavailable);
    });

    test('a finish error does not undo the activation', () async {
      store.finishError = StateError('store');
      await storeController.start(plan);
      expect(storeController.phase, PurchasePhase.activated);
    });

    test('checking while the store sheet is open does not poll', () async {
      final gate = Completer<StoreReceipt>();
      store.gate = gate.future;
      final running = storeController.start(plan);
      await Future<void>.delayed(Duration.zero);
      await storeController.check();
      expect(api.checks, 0);
      expect(api.submitted, isEmpty);
      gate.complete(
        const StoreReceipt(
          platform: 'google_play',
          productId: 'zludo_monthly',
          token: 'tok-1',
        ),
      );
      await running;
      expect(storeController.phase, PurchasePhase.activated);
    });
  });

  test('nothing happens after dispose', () async {
    final gate = Completer<void>();
    final slow = PurchaseController(
      api: _SlowApi(gate.future),
      launcher: launcher,
    );
    final running = slow.start(plan);
    slow.dispose();
    gate.complete();
    await running;
  });
}

class _Store implements StoreBillingGateway {
  final bought = <String>[];
  final finished = <String>[];
  Object? buyError;
  Object? finishError;
  Future<StoreReceipt>? gate;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<StoreReceipt> buy(String productId) async {
    bought.add(productId);
    final error = buyError;
    if (error != null) throw error;
    final pending = gate;
    if (pending != null) return pending;
    return StoreReceipt(
      platform: 'google_play',
      productId: productId,
      token: 'tok-${bought.length}',
    );
  }

  @override
  Future<void> finish(StoreReceipt receipt) async {
    final error = finishError;
    if (error != null) throw error;
    finished.add(receipt.token);
  }

  @override
  Future<List<StoreReceipt>> unfinished() async => const [];
}

class _SlowApi extends _Api {
  _SlowApi(this.gate);

  final Future<void> gate;

  @override
  Future<PurchaseOrder> startPurchase(
    String planId, {
    required String idempotencyKey,
  }) async {
    await gate;
    return super.startPurchase(planId, idempotencyKey: idempotencyKey);
  }
}
