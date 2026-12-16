import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';

class ApplicantsPage extends StatelessWidget {
  const ApplicantsPage({super.key, required this.jobId});

  final int jobId;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final job = app.postedJobById(jobId);
    if (job == null) return const Scaffold();

    return Scaffold(
      appBar: topBar(context, '🙋 Applicants – ${job.skill.en} ×${job.count}'),
      body: ScreenBody(
        children: [
          if (job.applicants.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Text('⏳', style: TextStyle(fontSize: 48)),
                  SizedBox(height: 8),
                  Text(
                    'No applicants yet',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  SmallText('Workers nearby can see your job'),
                ],
              ),
            ),
          for (final a in job.applicants)
            _ApplicantCard(job: job, applicant: a),
          if (job.applicants.isNotEmpty)
            SmallText('Hired: ${job.hiredCount} of ${job.count}', center: true),
        ],
      ),
    );
  }
}

class _ApplicantCard extends StatelessWidget {
  const _ApplicantCard({required this.job, required this.applicant});

  final PostedJob job;
  final Applicant applicant;

  void _hire(BuildContext context) {
    final ok = context.app.hire(job, applicant);
    showSnack(
      context,
      ok
          ? '✔ ${applicant.shortName} hired'
          : 'All ${job.count} positions are filled',
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = applicant;
    final status = a.status;
    final badge = a.verified
        ? const Tag('✔ ID')
        : (a.isNew ? const Tag('New', kind: TagKind.yellow) : null);

    return Opacity(
      opacity: status == ApplicantStatus.rejected ? 0.5 : 1,
      child: AppCard(
        children: [
          Row(
            spacing: 10,
            children: [
              const AvatarCircle(),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.shortName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SmallText(
                      '⭐${a.rating} • ${a.jobs} jobs • ${a.distanceKm} km',
                    ),
                  ],
                ),
              ),
              ?badge,
            ],
          ),
          Row(
            spacing: 10,
            children: [
              if (status == ApplicantStatus.pending) ...[
                Expanded(
                  child: BigButton(
                    label: '✔ HIRE',
                    padding: 10,
                    onPressed: () => _hire(context),
                  ),
                ),
                BigButton(
                  label: '✖',
                  color: kRed,
                  padding: 10,
                  onPressed: () => context.app.reject(a),
                ),
              ] else
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: status == ApplicantStatus.hired
                        ? const Tag('HIRED ✔')
                        : const Tag('Rejected', kind: TagKind.red),
                  ),
                ),
              BigButton(
                label: '📞',
                color: kBlue,
                padding: 10,
                onPressed: () =>
                    showSnack(context, '📞 Calling ${a.shortName}…'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
