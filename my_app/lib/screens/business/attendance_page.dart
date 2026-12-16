import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';

class AttendancePage extends StatelessWidget {
  const AttendancePage({super.key});

  Future<void> _payAll(BuildContext context) async {
    final app = context.app;
    final total = app.unpaidReachedTotal;
    final ok = await confirm(
      context,
      title: 'Pay ${formatRupees(total)} via UPI?',
      message: 'All workers who reached will be paid.',
      yes: 'PAY',
    );
    if (!ok || !context.mounted) return;
    final paid = app.payAllReached();
    showSnack(context, '✔ ${formatRupees(paid)} paid');
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final work = app.todaysWork;
    final unpaid = app.unpaidReachedTotal;

    return Scaffold(
      appBar: topBar(context, "✅ Today's Work – Attendance"),
      body: ScreenBody(
        bottom: BigButton(
          label: unpaid > 0
              ? 'PAY ALL ${formatRupees(unpaid)} VIA UPI 📲'
              : 'NOTHING TO PAY',
          onPressed: unpaid > 0 ? () => _payAll(context) : null,
        ),
        children: [
          if (work.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Text('👷', style: TextStyle(fontSize: 48)),
                  SizedBox(height: 8),
                  Text(
                    'No workers hired for today',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  SmallText('Hire applicants for a job that starts today'),
                ],
              ),
            ),
          for (final (job, a) in work)
            _WorkerAttendanceCard(job: job, worker: a),
        ],
      ),
    );
  }
}

class _WorkerAttendanceCard extends StatelessWidget {
  const _WorkerAttendanceCard({required this.job, required this.worker});

  final PostedJob job;
  final Applicant worker;

  Future<void> _markAbsent(BuildContext context) async {
    final ok = await confirm(
      context,
      title: '${worker.shortName} did not come?',
      yes: 'YES',
      color: kRed,
    );
    if (ok && context.mounted) context.app.markAbsent(worker);
  }

  Future<void> _pay(BuildContext context) async {
    final ok = await confirm(
      context,
      title: 'Pay ${formatRupees(job.pay)} to ${worker.shortName}?',
      yes: 'PAY',
    );
    if (!ok || !context.mounted) return;
    context.app.pay(worker);
    showSnack(
      context,
      '✔ ${formatRupees(job.pay)} paid to ${worker.shortName}',
    );
  }

  void _report(BuildContext context) {
    context.app.reportAbsent(worker);
    showSnack(context, '⚠ Reported. We will review it');
  }

  void _rate(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _RateSheet(worker: worker),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = worker;
    final callButton = BigButton(
      label: '📞',
      color: kBlue,
      padding: 10,
      onPressed: () => showSnack(context, '📞 Calling ${a.shortName}…'),
    );

    final Tag tag;
    final List<Widget> actions;
    switch (a.attendance) {
      case Attendance.reached:
        tag = Tag('✔ Reached ${a.reachedAt ?? ''}');
        actions = [
          Expanded(
            child: a.paid
                ? const Align(
                    alignment: Alignment.centerLeft,
                    child: Tag('✔ PAID'),
                  )
                : BigButton(
                    label: '💵 PAY ${formatRupees(job.pay)}',
                    padding: 10,
                    onPressed: () => _pay(context),
                  ),
          ),
          BigButton(
            label: a.givenRating == null ? '⭐ RATE' : '⭐ ${a.givenRating}',
            color: kBlue,
            outlined: true,
            padding: 10,
            onPressed: a.givenRating == null ? () => _rate(context) : null,
          ),
        ];
      case Attendance.absent:
        tag = const Tag('✖ Not came', kind: TagKind.red);
        actions = [
          Expanded(
            child: BigButton(
              label: a.reported ? '⚠ REPORTED' : '⚠ REPORT',
              color: kRed,
              padding: 10,
              onPressed: a.reported ? null : () => _report(context),
            ),
          ),
          callButton,
        ];
      case Attendance.expected:
        tag = const Tag('⏳ On the way', kind: TagKind.yellow);
        actions = [
          Expanded(
            child: BigButton(
              label: '✖ NOT CAME',
              color: kRed,
              padding: 10,
              onPressed: () => _markAbsent(context),
            ),
          ),
          callButton,
        ];
    }

    return AppCard(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                '${job.skill.emoji} ${a.shortName}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            tag,
          ],
        ),
        Row(spacing: 10, children: actions),
      ],
    );
  }
}

class _RateSheet extends StatefulWidget {
  const _RateSheet({required this.worker});

  final Applicant worker;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  int _stars = 4;
  final Set<String> _tags = {};

  static const _options = ['👍 On time', '💪 Good work', '🤝 Polite'];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            SmallText('Rate ${widget.worker.shortName}', center: true),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 1; i <= 5; i++)
                  GestureDetector(
                    onTap: () => setState(() => _stars = i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        i <= _stars ? '⭐' : '☆',
                        style: const TextStyle(fontSize: 36),
                      ),
                    ),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final o in _options)
                  Pill(
                    label: o,
                    selected: _tags.contains(o),
                    onTap: () => setState(() {
                      if (!_tags.add(o)) _tags.remove(o);
                    }),
                  ),
              ],
            ),
            SizedBox(
              width: double.infinity,
              child: BigButton(
                label: 'SUBMIT',
                onPressed: () {
                  context.app.rate(widget.worker, _stars);
                  Navigator.pop(context);
                  showSnack(context, '⭐ Thanks for rating');
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
