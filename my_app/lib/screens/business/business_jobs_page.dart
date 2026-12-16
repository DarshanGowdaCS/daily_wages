import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../widgets.dart';
import 'attendance_page.dart';
import 'business_home_page.dart';

class BusinessJobsPage extends StatelessWidget {
  const BusinessJobsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final todays = app.todaysWork.length;
    return Scaffold(
      appBar: topBar(context, '📢 My Posted Jobs'),
      body: ScreenBody(
        bottom: BigButton(
          label: '➕ ${context.tr('post_job')}',
          onPressed: () => openPostJob(context),
        ),
        children: [
          AppCard(
            color: const Color(0xFFEFF6FF),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AttendancePage()),
            ),
            children: [
              Row(
                spacing: 10,
                children: [
                  const Text('✅', style: TextStyle(fontSize: 30)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Today's Work – Attendance & Pay",
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        SmallText(
                          todays == 0
                              ? 'No workers hired for today yet'
                              : '$todays workers hired for today',
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ],
          ),
          if (app.postedJobs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: SmallText('No jobs yet', center: true),
            ),
          for (final job in app.postedJobs)
            PostedJobCard(job: job, detailed: true),
        ],
      ),
    );
  }
}
