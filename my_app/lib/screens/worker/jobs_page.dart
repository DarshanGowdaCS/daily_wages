import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'job_detail_page.dart';

void applyToJob(BuildContext context, Job job) {
  final ok = context.app.applyTo(job);
  showSnack(
    context,
    ok ? '✔ Applied. The owner will contact you' : 'You already applied',
  );
}

void callBusiness(BuildContext context, String name) =>
    showSnack(context, '📞 Calling $name…');

class JobsPage extends StatefulWidget {
  const JobsPage({super.key});

  @override
  State<JobsPage> createState() => _JobsPageState();
}

class _JobsPageState extends State<JobsPage> {
  DateTime? _day;
  Skill? _skill;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final jobs = app.jobsNearby.where((j) {
      if (_day != null && !DateUtils.isSameDay(j.date, _day)) return false;
      if (_skill != null && j.skill != _skill) return false;
      return true;
    }).toList();
    final mySkills = Skill.workerOptions.where(app.skills.contains);

    return Scaffold(
      appBar: topBar(context, '🔍 ${context.tr('jobs_near')}'),
      body: ScreenBody(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                Pill(
                  label: 'Today',
                  selected: _day == today(),
                  onTap: () =>
                      setState(() => _day = _day == today() ? null : today()),
                ),
                Pill(
                  label: 'Tomorrow',
                  selected: _day == tomorrow(),
                  onTap: () => setState(
                    () => _day = _day == tomorrow() ? null : tomorrow(),
                  ),
                ),
                for (final s in mySkills)
                  Pill(
                    label: '${s.emoji} ${s.label(app.language)}',
                    selected: _skill == s,
                    onTap: () =>
                        setState(() => _skill = _skill == s ? null : s),
                  ),
              ],
            ),
          ),
          if (jobs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Text('🔎', style: TextStyle(fontSize: 48)),
                  SizedBox(height: 8),
                  Text(
                    'No jobs found',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  SmallText('Try another filter or a bigger work area'),
                ],
              ),
            ),
          for (final job in jobs) JobCard(job: job),
        ],
      ),
    );
  }
}

class JobCard extends StatelessWidget {
  const JobCard({super.key, required this.job});

  final Job job;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final application = app.applicationFor(job);
    final status = application?.status;

    Widget action;
    switch (status) {
      case null:
        action = BigButton(
          label: '✔ ${context.tr('apply')}',
          padding: 8,
          onPressed: () => applyToJob(context, job),
        );
      case ApplicationStatus.waiting:
        action = const Align(
          alignment: Alignment.centerLeft,
          child: Tag('⏳ APPLIED – WAITING', kind: TagKind.yellow),
        );
      case ApplicationStatus.accepted:
        action = const Align(
          alignment: Alignment.centerLeft,
          child: Tag('ACCEPTED ✔'),
        );
      case ApplicationStatus.full:
        action = const Align(
          alignment: Alignment.centerLeft,
          child: Tag('✖ FULL', kind: TagKind.red),
        );
    }

    return AppCard(
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => JobDetailPage(job: job))),
      children: [
        Row(
          spacing: 10,
          children: [
            Text(job.skill.emoji, style: const TextStyle(fontSize: 30)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    job.title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SmallText('📍 ${job.distanceKm} km • ${job.business}'),
                ],
              ),
            ),
            if (job.rating != null)
              Tag(
                '⭐${job.rating}',
                kind: job.rating! >= 4.3 ? TagKind.green : TagKind.yellow,
              ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Wage('${formatRupees(job.wage)} / day'),
            if (job.date != today())
              Tag(dayLabel(job.date), kind: TagKind.blue)
            else
              SmallText('👥 ${job.needed} needed'),
          ],
        ),
        Row(
          spacing: 10,
          children: [
            Expanded(child: action),
            if (status != ApplicationStatus.full)
              SizedBox(
                width: 56,
                child: BigButton(
                  label: '📞',
                  color: kBlue,
                  padding: 8,
                  onPressed: () => callBusiness(context, job.business),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
