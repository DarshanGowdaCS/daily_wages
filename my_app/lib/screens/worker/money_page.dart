import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';

class MoneyPage extends StatelessWidget {
  const MoneyPage({super.key});

  Future<void> _report(BuildContext context) async {
    final app = context.app;
    if (app.monthPending == 0) {
      showSnack(context, 'No pending payments');
      return;
    }
    final ok = await confirm(
      context,
      title: 'Payment not received?',
      message:
          'Report ${formatRupees(app.monthPending)} as unpaid. We will contact the business.',
      yes: 'REPORT',
      color: kRed,
    );
    if (!ok || !context.mounted) return;
    final count = app.reportPendingPayments();
    showSnack(
      context,
      count > 0 ? '⚠ Reported. We will follow up' : 'Already reported',
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Scaffold(
      appBar: topBar(context, '💰 ${context.tr('my_money')}'),
      body: ScreenBody(
        bottom: BigButton(
          label: '⚠ PAYMENT NOT RECEIVED? REPORT',
          color: kRed,
          fontSize: 15,
          onPressed: () => _report(context),
        ),
        children: [
          AppCard(
            color: const Color(0xFFDCFCE7),
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SmallText('This Month'),
              Wage(formatRupees(app.monthTotal), size: 40),
              SmallText('${app.daysWorked} days worked'),
            ],
          ),
          TileGrid(
            columns: 2,
            children: [
              BigTile(
                emoji: '✅',
                label: 'Received\n${formatRupees(app.monthReceived)}',
              ),
              if (app.monthPending > 0)
                BigTile(
                  emoji: '⏳',
                  label: 'Pending\n${formatRupees(app.monthPending)}',
                  labelColor: kRed,
                )
              else
                const BigTile(emoji: '🎉', label: 'No pending\npayment'),
            ],
          ),
          AppCard(
            children: [
              for (final r in app.records)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '${r.skill?.emoji ?? '📅'} ${r.skill == null ? r.title : r.when}',
                          style: const TextStyle(fontSize: 15),
                        ),
                      ),
                      Text(
                        '${formatRupees(r.amount)} ${r.paid ? '✅' : (r.reported ? '⚠' : '⏳')}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
