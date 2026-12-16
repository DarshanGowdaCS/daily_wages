import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../widgets.dart';

class MyJobsPage extends StatelessWidget {
  const MyJobsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final past = app.records.where((r) => r.when != 'Today' && r.days == 1);

    return Scaffold(
      appBar: topBar(context, '📋 ${context.tr('my_jobs')}'),
      body: ScreenBody(
        children: [
          for (final a in app.applications) _ApplicationCard(application: a),
          if (app.applications.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: SmallText(
                'No jobs yet. Tap Jobs to find work.',
                center: true,
              ),
            ),
          const SmallText('Past work', center: true),
          for (final r in past)
            AppCard(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${r.skill?.emoji ?? ''} ${r.title}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Wage(
                      '${formatRupees(r.amount)} ${r.paid ? '✔ Paid' : '⏳'}',
                      size: 16,
                    ),
                  ],
                ),
                SmallText(r.when),
              ],
            ),
        ],
      ),
    );
  }
}

class _ApplicationCard extends StatelessWidget {
  const _ApplicationCard({required this.application});

  final JobApplication application;

  @override
  Widget build(BuildContext context) {
    final job = application.job;
    final status = application.status;
    final tag = switch (status) {
      ApplicationStatus.accepted => const Tag('ACCEPTED ✔'),
      ApplicationStatus.waiting => const Tag('⏳ WAITING', kind: TagKind.yellow),
      ApplicationStatus.full => const Tag('✖ FULL', kind: TagKind.red),
    };

    return AppCard(
      borderColor: status == ApplicationStatus.accepted ? context.accent : null,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                '${job.skill.emoji} ${job.skill.en} – ${job.business}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            tag,
          ],
        ),
        SmallText(
          status == ApplicationStatus.accepted
              ? '${dayLabel(job.date)} ${formatTime(job.start)} • 📍 ${job.distanceKm} km'
              : '${dayLabel(job.date)} • ${formatRupees(job.wage)} / day',
        ),
        if (status == ApplicationStatus.accepted)
          application.checkedInAt == null
              ? BigButton(
                  label: '📍 I REACHED (Check-in)',
                  onPressed: () {
                    context.app.checkIn(application);
                    showSnack(context, '✔ Checked in. Have a good day!');
                  },
                )
              : Tag('✔ At work since ${application.checkedInAt}'),
      ],
    );
  }
}
