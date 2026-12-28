import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../subscription_api.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'subscription_page.dart';

/// "My Subscription": the plan the server says is running, what it still
/// allows, the plans and payments before it, and a way to re-check with the
/// server. Nothing here is stored on the device.
class MySubscriptionPage extends StatefulWidget {
  const MySubscriptionPage({super.key});

  @override
  State<MySubscriptionPage> createState() => _MySubscriptionPageState();
}

class _MySubscriptionPageState extends State<MySubscriptionPage> {
  List<PaymentRecord>? _payments;
  List<SubscriptionPeriod>? _periods;
  Object? _error;
  bool _loading = true;
  bool _restoring = false;
  String? _restored;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await app.refreshSubscription();
      final payments = await app.subscriptionApi.paymentHistory();
      final periods = await app.subscriptionApi.subscriptionHistory();
      if (!mounted) return;
      setState(() {
        _payments = payments;
        _periods = periods;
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
        _error = e;
        _loading = false;
      });
    }
  }

  // Plans belong to the account, so the server's answer is what counts. On a
  // device with a store, purchases it still holds are sent to the server first.
  Future<void> _restore() async {
    if (_restoring) return;
    setState(() {
      _restoring = true;
      _restored = null;
    });
    var found = 0;
    try {
      found = await AppScope.read(context).restorePurchases();
    } on AccountApiException {
      // _load below shows what the server could not do.
    }
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    setState(() {
      _restoring = false;
      _restored = _error != null
          ? null
          : context.tr(found > 0 ? 'restore_found' : 'restore_done');
    });
  }

  void _openPlans() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const SubscriptionPage(popAfterActivate: true),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final info = context.app.subscription;
    final payments = _payments;
    final periods = _periods;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: topBar(context, context.tr('my_subscription')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(kSpaceM),
            children: [
              SubscriptionSummaryCard(onAction: _openPlans),
              if (info.isActive) ...[
                const SizedBox(height: kSpaceM),
                ActionButton(
                  label: context.tr('plan_extend'),
                  onPressed: _openPlans,
                ),
              ],
              const SizedBox(height: kSpaceM),
              Text(
                context.tr('plan_terms'),
                style: const TextStyle(
                  fontSize: 14,
                  color: kMuted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: kSpaceL),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _restoring || _loading ? null : _restore,
                child: Text(
                  context.tr('restore_purchases'),
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              const SizedBox(height: kSpaceS),
              Semantics(
                liveRegion: true,
                child: Text(
                  _restored ?? context.tr('restore_note'),
                  style: TextStyle(
                    fontSize: 14,
                    color: _restored == null ? kMuted : kGreenDark,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: kSpaceL),
              if (_loading && payments == null)
                const Padding(
                  padding: EdgeInsets.all(kSpaceXL),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                _HistoryFailed(error: _error!, onRetry: _load)
              else ...[
                _SectionTitle(context.tr('pay_history')),
                if (payments == null || payments.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: kSpaceM),
                    child: Text(
                      context.tr('pay_history_empty'),
                      style: const TextStyle(fontSize: 16, color: kMuted),
                    ),
                  )
                else
                  for (final p in payments) _PaymentTile(payment: p),
                if (periods != null && periods.isNotEmpty) ...[
                  const SizedBox(height: kSpaceL),
                  _SectionTitle(context.tr('sub_history')),
                  for (final p in periods) _PeriodTile(period: p),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: kSpaceS),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: kText,
        ),
      ),
    ),
  );
}

class _HistoryFailed extends StatelessWidget {
  const _HistoryFailed({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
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
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: onRetry,
        child: Text(context.tr('retry'), style: const TextStyle(fontSize: 16)),
      ),
    ],
  );
}

/// The server's payment words as text, with the raw word when it is new.
String paymentStatusText(BuildContext context, String status) {
  const known = {
    'paid',
    'pending',
    'failed',
    'cancelled',
    'refunded',
    'partially_refunded',
  };
  final key = switch (status) {
    'created' || 'processing' => 'pay_st_pending',
    _ when known.contains(status) => 'pay_st_$status',
    _ => null,
  };
  return key == null ? status : context.tr(key);
}

String periodStatusText(BuildContext context, String status) =>
    switch (status) {
      'active' => context.tr('sub_active'),
      'expired' => context.tr('sub_expired'),
      'cancelled' => context.tr('sub_cancelled'),
      'revoked' => context.tr('sub_revoked'),
      'refunded' => context.tr('pay_st_refunded'),
      'pending' => context.tr('pay_st_pending'),
      _ => status,
    };

class _PaymentTile extends StatelessWidget {
  const _PaymentTile({required this.payment});

  final PaymentRecord payment;

  @override
  Widget build(BuildContext context) {
    final date = payment.createdAt;
    final status = paymentStatusText(context, payment.status);
    final amount = formatRupees(payment.amountInr);
    return Semantics(
      container: true,
      label: '${payment.planName}, $amount, $status',
      child: ExcludeSemantics(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            payment.planName,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            [
              if (date != null) formatDate(date.toLocal()),
              status,
              if (payment.refundedAmountInr > 0)
                '${context.tr('pay_st_refunded')} ${formatRupees(payment.refundedAmountInr)}',
            ].join(' · '),
            style: const TextStyle(fontSize: 14, color: kMuted),
          ),
          trailing: Text(
            amount,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }
}

class _PeriodTile extends StatelessWidget {
  const _PeriodTile({required this.period});

  final SubscriptionPeriod period;

  @override
  Widget build(BuildContext context) {
    final start = period.startsAt;
    final end = period.expiresAt;
    final used = period.contactsUsed;
    final range = [
      if (start != null) formatDate(start.toLocal()),
      if (end != null) formatDate(end.toLocal()),
    ].join(' – ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        period.planName,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        [
          periodStatusText(context, period.status),
          if (range.isNotEmpty) range,
          if (used != null && period.contactsLimit != null)
            context.tr('sub_contacts_used').replaceAll('{n}', '$used'),
        ].join(' · '),
        style: const TextStyle(fontSize: 14, color: kMuted),
      ),
    );
  }
}
