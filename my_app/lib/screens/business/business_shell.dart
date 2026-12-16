import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../widgets.dart';
import 'business_home_page.dart';
import 'business_jobs_page.dart';
import 'business_profile_page.dart';
import 'find_workers_page.dart';

class BusinessShell extends StatefulWidget {
  const BusinessShell({super.key});

  @override
  State<BusinessShell> createState() => _BusinessShellState();
}

class _BusinessShellState extends State<BusinessShell> {
  int _index = 0;

  void _go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          BusinessHomePage(onSwitchTab: _go),
          const BusinessJobsPage(),
          const FindWorkersPage(),
          const BusinessProfilePage(),
        ],
      ),
      bottomNavigationBar: EmojiNavBar(
        index: _index,
        onTap: _go,
        items: [
          NavItem(Icons.home_filled, context.tr('home')),
          NavItem(Icons.campaign, context.tr('jobs')),
          NavItem(Icons.groups, context.tr('workers')),
          NavItem(Icons.business, context.tr('profile')),
        ],
      ),
    );
  }
}
