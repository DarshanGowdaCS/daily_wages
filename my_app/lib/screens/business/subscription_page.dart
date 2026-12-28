import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../subscription_api.dart';
import '../../theme.dart';
import '../../widgets.dart';

/// Status from the server, with the plan, end date and contacts left. When
/// [onAction] is given and the plan is not running, a button leads to plans.
class SubscriptionSummaryCard extends StatelessWidget {
  const SubscriptionSummaryCard({super.key, this.onAction});

  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final info = context.app.subscription;
    final (icon, color, background, title, note) = switch (info.state) {
      SubscriptionState.active => (
        Icons.check_circle,
        kGreenDark,
        const Color(0xFFE8F5E9),
        'sub_active',
        null,
      ),
      SubscriptionState.expired => (
        Icons.timer_off_outlined,
        kOrange,
        const Color(0xFFFFF3E0),
        'sub_expired',
        'sub_expired_note',
      ),
      SubscriptionState.cancelled => (
        Icons.cancel_outlined,
        kMuted,
        const Color(0xFFF1F3F4),
        'sub_cancelled',
        'sub_cancelled_note',
      ),
      SubscriptionState.paymentPending => (
        Icons.hourglass_top,
        kBlue,
        kBlueLight,
        'sub_pending',
        'sub_pending_note',
      ),
      SubscriptionState.notSubscribed => (
        Icons.lock_outline,
        kMuted,
        const Color(0xFFF1F3F4),
        'sub_none',
        'plans_subtitle',
      ),
    };
    final expiry = info.expiresAt;
    final left = info.contactsRemaining;
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(kSpaceM),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(kRadiusM),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(width: kSpaceM),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        context.tr(title),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                      if (info.planName != null)
                        Text(
                          info.planName!,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: kText,
                          ),
                        ),
                      if (info.isActive && expiry != null)
                        Text(
                          context
                              .tr('sub_valid_until')
                              .replaceAll('{date}', formatDate(expiry)),
                          style: const TextStyle(fontSize: 15, color: kText),
                        ),
                      if (info.isActive && info.daysRemaining != null)
                        Text(
                          context
                              .tr('sub_days_left')
                              .replaceAll('{n}', '${info.daysRemaining}'),
                          style: const TextStyle(fontSize: 15, color: kText),
                        ),
                      if (info.isActive && left != null)
                        Text(
                          context
                              .tr('sub_contacts_left')
                              .replaceAll('{n}', '$left'),
                          style: const TextStyle(fontSize: 15, color: kText),
                        ),
                      if (info.isActive && left == null)
                        Text(
                          context.tr('plan_unlimited'),
                          style: const TextStyle(fontSize: 15, color: kText),
                        ),
                      if (note != null)
                        Text(
                          context.tr(note),
                          style: const TextStyle(fontSize: 15, color: kText),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (onAction != null && !info.isActive) ...[
              const SizedBox(height: kSpaceM),
              ActionButton(
                label: context.tr(
                  info.state == SubscriptionState.expired
                      ? 'plan_renew'
                      : 'choose_plan',
                ),
                onPressed: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Choose Your Plan": plans come from the server, payment is confirmed by
/// the server, and only then does the subscription count.
class SubscriptionPage extends StatefulWidget {
  /// [popAfterActivate] returns to the previous screen, with `true`, once the
  /// server has confirmed the payment.
  const SubscriptionPage({super.key, this.popAfterActivate = false});

  final bool popAfterActivate;

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage>
    with WidgetsBindingObserver {
  late final PurchaseController _purchase;
  List<SubscriptionPlan>? _plans;
  Object? _loadError;
  bool _loading = true;
  String? _chosen;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final app = AppScope.read(context);
    _purchase = PurchaseController(
      api: app.subscriptionApi,
      store: app.storeBilling,
    )..addListener(_onPurchase);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _purchase
      ..removeListener(_onPurchase)
      ..dispose();
    super.dispose();
  }

  // The user may have paid in another app; ask the server when they return.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _purchase.check();
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final plans = await app.subscriptionApi.plans();
      await app.refreshSubscription();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      if (e is AccountApiException &&
          e.error == AccountError.sessionExpired &&
          handleAccountError(context, e) == null) {
        return;
      }
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  Future<void> _onPurchase() async {
    if (!mounted) return;
    final phase = _purchase.phase;
    if (phase == PurchasePhase.failed &&
        _purchase.error == AccountError.sessionExpired) {
      handleAccountError(
        context,
        const AccountApiException(AccountError.sessionExpired),
      );
      return;
    }
    if (phase == PurchasePhase.activated && !_finished) {
      _finished = true;
      final navigator = Navigator.of(context);
      try {
        await AppScope.read(context).refreshSubscription();
      } on Object {
        // The server already confirmed; the next refresh shows the plan.
      }
      if (!mounted) return;
      if (widget.popAfterActivate && navigator.canPop()) {
        navigator.pop(true);
        return;
      }
    }
    setState(() {});
  }

  void _subscribe(SubscriptionPlan plan) {
    _finished = false;
    setState(() => _chosen = plan.id);
    _purchase.start(plan);
  }

  @override
  Widget build(BuildContext context) {
    final info = context.app.subscription;
    final plans = _plans;
    final label = switch (info.state) {
      SubscriptionState.active => 'plan_extend',
      SubscriptionState.expired || SubscriptionState.cancelled => 'plan_renew',
      _ => 'plan_subscribe',
    };
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: topBar(context, context.tr('choose_plan')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kSpaceM),
          children: [
            Text(
              context.tr('plans_subtitle'),
              style: const TextStyle(fontSize: 16, color: kMuted),
            ),
            const SizedBox(height: kSpaceM),
            if (info.state != SubscriptionState.notSubscribed) ...[
              const SubscriptionSummaryCard(),
              const SizedBox(height: kSpaceM),
            ],
            ListenableBuilder(
              listenable: _purchase,
              builder: (context, _) => _PurchaseNotice(
                controller: _purchase,
                onCheck: _purchase.check,
                onStop: _purchase.stopWaiting,
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(kSpaceXL),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_loadError != null)
              _LoadFailed(error: _loadError!, onRetry: _load)
            else if (plans == null || plans.isEmpty)
              Padding(
                padding: const EdgeInsets.all(kSpaceL),
                child: Text(
                  context.tr('plans_empty'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, color: kMuted),
                ),
              )
            else
              ListenableBuilder(
                listenable: _purchase,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: kSpaceM,
                  children: [
                    for (final plan in plans)
                      _PlanCard(
                        plan: plan,
                        label: context.tr(label),
                        highlighted: plan.recommended && plans.length > 1,
                        loading:
                            _chosen == plan.id &&
                            _purchase.phase == PurchasePhase.starting,
                        onSubscribe: _purchase.busy
                            ? null
                            : () => _subscribe(plan),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: kSpaceL),
            Text(
              context.tr('plan_terms'),
              style: const TextStyle(fontSize: 14, color: kMuted, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: kSpaceM,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            accountErrorText(context, error),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, color: kRed),
          ),
        ),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
          onPressed: onRetry,
          child: Text(
            context.tr('retry'),
            style: const TextStyle(fontSize: 16),
          ),
        ),
      ],
    );
  }
}

class _PurchaseNotice extends StatelessWidget {
  const _PurchaseNotice({
    required this.controller,
    required this.onCheck,
    required this.onStop,
  });

  final PurchaseController controller;
  final VoidCallback onCheck;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final phase = controller.phase;
    final (icon, color, background, title, note) = switch (phase) {
      PurchasePhase.idle => (null, kText, Colors.white, '', null),
      PurchasePhase.starting => (
        Icons.lock_clock,
        kBlue,
        kBlueLight,
        'pay_starting',
        null,
      ),
      PurchasePhase.awaitingPayment => (
        Icons.hourglass_top,
        kBlue,
        kBlueLight,
        'pay_waiting',
        'pay_waiting_note',
      ),
      PurchasePhase.activated => (
        Icons.check_circle,
        kGreenDark,
        const Color(0xFFE8F5E9),
        'pay_success',
        null,
      ),
      PurchasePhase.failed => (
        Icons.error_outline,
        kRed,
        const Color(0xFFFFEBEE),
        'pay_failed',
        null,
      ),
      PurchasePhase.cancelled => (
        Icons.cancel_outlined,
        kMuted,
        const Color(0xFFF1F3F4),
        'pay_cancelled',
        null,
      ),
      PurchasePhase.unconfirmed => (
        Icons.sync_problem,
        kOrange,
        const Color(0xFFFFF3E0),
        'pay_unconfirmed',
        null,
      ),
    };
    if (icon == null) return const SizedBox.shrink();
    final failure = controller.error;
    final canCheck =
        phase == PurchasePhase.awaitingPayment ||
        phase == PurchasePhase.unconfirmed;
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpaceM),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Container(
          padding: const EdgeInsets.all(kSpaceM),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(kRadiusM),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: kSpaceS,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: color, size: 28),
                  const SizedBox(width: kSpaceM),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          failure != null && phase == PurchasePhase.failed
                              ? (failure == AccountError.unavailable
                                    ? context.tr('pay_unavailable')
                                    : accountErrorText(
                                        context,
                                        AccountApiException(failure),
                                      ))
                              : context.tr(title),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                        if (note != null)
                          Text(
                            context.tr(note),
                            style: const TextStyle(fontSize: 15, color: kText),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (canCheck) ...[
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: onCheck,
                  child: Text(
                    context.tr('check_again'),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: onStop,
                  child: Text(
                    context.tr('pay_stop'),
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.label,
    required this.highlighted,
    required this.loading,
    required this.onSubscribe,
  });

  final SubscriptionPlan plan;
  final String label;
  final bool highlighted;
  final bool loading;
  final VoidCallback? onSubscribe;

  @override
  Widget build(BuildContext context) {
    final limit = plan.contactLimit;
    final contacts = limit == null
        ? context.tr('plan_unlimited')
        : context.tr('plan_limit').replaceAll('{n}', '$limit');
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(kSpaceM),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(kRadiusM),
          border: Border.all(
            color: highlighted ? kBlue : kBorder,
            width: highlighted ? 2 : 1,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: kSpaceS,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    plan.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: kText,
                    ),
                  ),
                ),
                if (highlighted)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: kBlueLight,
                      borderRadius: BorderRadius.circular(32),
                    ),
                    child: Text(
                      context.tr('plan_recommended'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: kBlue,
                      ),
                    ),
                  ),
              ],
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: kSpaceS,
              children: [
                Text(
                  formatRupees(plan.priceInr),
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: kText,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    context
                        .tr('plan_duration')
                        .replaceAll('{n}', '${plan.durationDays}'),
                    style: const TextStyle(fontSize: 16, color: kMuted),
                  ),
                ),
              ],
            ),
            for (final line in [contacts, ...plan.benefits])
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check, size: 20, color: kGreenDark),
                  const SizedBox(width: kSpaceS),
                  Expanded(
                    child: Text(
                      line,
                      style: const TextStyle(fontSize: 16, color: kText),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: kSpaceS),
            ActionButton(
              label: label,
              loading: loading,
              onPressed: onSubscribe,
            ),
          ],
        ),
      ),
    );
  }
}
