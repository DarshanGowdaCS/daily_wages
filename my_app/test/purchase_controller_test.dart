import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/account_api.dart';
import 'package:my_app/subscription_api.dart';

class _Api implements SubscriptionApi {
  final polls = <PaymentStatus>[];
  Object? startError;
  Object? pollError;
  Uri? checkout = Uri.parse('https://pay.example.com/o1');
  int starts = 0;
  int checks = 0;
  final keys = <String>[];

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
    return PurchaseOrder(id: 'o1', checkoutUrl: checkout);
  }

  @override
  Future<PaymentStatus> purchaseStatus(String orderId) async {
    checks++;
    final error = pollError;
    if (error != null) throw error;
    return polls.isEmpty ? PaymentStatus.pending : polls.removeAt(0);
  }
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
