import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'applicants_page.dart';
import 'post_job_page.dart';

Future<void> openPostJob(BuildContext context) async {
  final posted = await Navigator.of(context)
      .push<bool>(MaterialPageRoute(builder: (_) => const PostJobPage()));
  if (posted == true && context.mounted) {
    showSnack(context, '✔ Job posted. Workers nearby can see it now');
  }
}

void openApplicants(BuildContext context, PostedJob job) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ApplicantsPage(jobId: job.id)),
  );
}

class PostedJobCard extends StatelessWidget {
  const PostedJobCard({super.key, required this.job, this.detailed = false});

  final PostedJob job;
  final bool detailed;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: () => openApplicants(context, job),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${job.skill.emoji} ${job.skill.en} ×${job.count}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const Tag('LIVE', kind: TagKind.blue),
          ],
        ),
        SmallText(
          '${job.when} • ${job.appliedCount} applied • ${job.hiredCount} accepted',
        ),
        if (detailed) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Wage('${formatRupees(job.pay)} / day', size: 18),
              const Text(
                'See applicants ➜',
                style: TextStyle(fontWeight: FontWeight.w800, color: kBlue),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class BusinessHomePage extends StatelessWidget {
  const BusinessHomePage({super.key, required this.onSwitchTab});

  final ValueChanged<int> onSwitchTab;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Scaffold(
      appBar: topBar(context, '🏢 ${app.businessName}'),
      body: ScreenBody(
        children: [
          BigButton(
            label: '➕ ${context.tr('post_job')}',
            fontSize: 22,
            padding: 24,
            onPressed: () => openPostJob(context),
          ),
          BigButton(
            label: '🔍 ${context.tr('find_workers')}',
            outlined: true,
            padding: 14,
            onPressed: () => onSwitchTab(2),
          ),
          TileGrid(
            columns: 3,
            spacing: 8,
            children: [
              BigTile(
                emoji: '📢',
                label: '${app.activeJobs}',
                sub: 'Active',
                onTap: () => onSwitchTab(1),
              ),
              BigTile(
                emoji: '🙋',
                label: '${app.totalApplied}',
                sub: 'Applied',
                onTap: () => onSwitchTab(1),
              ),
              BigTile(
                emoji: '✅',
                label: '${app.totalHired}',
                sub: 'Hired',
                onTap: () => onSwitchTab(1),
              ),
            ],
          ),
          if (app.postedJobs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: SmallText(
                'No jobs yet. Post your first job!',
                center: true,
              ),
            ),
          for (final job in app.postedJobs) PostedJobCard(job: job),
        ],
      ),
    );
  }
}
