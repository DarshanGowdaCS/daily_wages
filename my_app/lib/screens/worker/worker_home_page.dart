import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'money_page.dart';

class WorkerHomePage extends StatelessWidget {
  const WorkerHomePage({super.key, required this.onSwitchTab});

  final ValueChanged<int> onSwitchTab;

  void _showRating(BuildContext context) {
    final app = context.app;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          '⭐ My Rating',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Text(
          '${app.workerRating} ★ from ${app.workerJobsDone} jobs.\n\n'
          'On-time work and good work raise your rating.',
          style: const TextStyle(fontSize: 16, height: 1.5),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final newJobs = app.newJobsCount;
    return Scaffold(
      appBar: topBar(
        context,
        '🙏 ${context.tr('namaste')}, ${app.workerFirstName}',
      ),
      body: ScreenBody(
        children: [
          AppCard(
            color: const Color(0xFFDCFCE7),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('available_today'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Switch(value: app.available, onChanged: app.setAvailable),
                  SizedBox(
                    width: 32,
                    child: Text(
                      app.available ? 'ON' : 'OFF',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: app.available ? kGreenDark : kMuted,
                      ),
                    ),
                  ),
                ],
              ),
              SmallText(
                app.available
                    ? context.tr('owners_see')
                    : 'Business owners cannot see you',
              ),
            ],
          ),
          BigButton(
            label: '🔍 ${context.tr('find_work')}',
            fontSize: 22,
            padding: 24,
            onPressed: () => onSwitchTab(1),
          ),
          TileGrid(
            columns: 2,
            children: [
              BigTile(
                emoji: '📋',
                label: context.tr('my_jobs'),
                onTap: () => onSwitchTab(2),
              ),
              BigTile(
                emoji: '💰',
                label: context.tr('my_money'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const MoneyPage()),
                ),
              ),
              BigTile(
                emoji: '⭐',
                label: context.tr('my_rating'),
                sub: '${app.workerRating} ★',
                onTap: () => _showRating(context),
              ),
              BigTile(
                emoji: '🆘',
                label: context.tr('help'),
                onTap: () => showHelpDialog(context),
              ),
            ],
          ),
          if (app.alertsOn)
            AppCard(
              onTap: () => onSwitchTab(1),
              children: [
                Row(
                  spacing: 10,
                  children: [
                    const Text('🔔', style: TextStyle(fontSize: 30)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            newJobs == 0
                                ? 'No new jobs right now'
                                : '$newJobs new jobs near you',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SmallText('Tap to see'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}
