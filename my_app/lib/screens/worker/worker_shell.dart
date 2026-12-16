import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../widgets.dart';
import 'jobs_page.dart';
import 'my_jobs_page.dart';
import 'worker_home_page.dart';
import 'worker_profile_page.dart';

class WorkerShell extends StatefulWidget {
  const WorkerShell({super.key});

  @override
  State<WorkerShell> createState() => _WorkerShellState();
}

class _WorkerShellState extends State<WorkerShell> {
  int _index = 0;

  void _go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          WorkerHomePage(onSwitchTab: _go),
          const JobsPage(),
          const MyJobsPage(),
          const WorkerProfilePage(),
        ],
      ),
      bottomNavigationBar: EmojiNavBar(
        index: _index,
        onTap: _go,
        items: [
          NavItem(Icons.home_filled, context.tr('home')),
          NavItem(Icons.work, context.tr('jobs')),
          NavItem(Icons.assignment, context.tr('my_jobs')),
          NavItem(Icons.account_circle, context.tr('me')),
        ],
      ),
    );
  }
}
