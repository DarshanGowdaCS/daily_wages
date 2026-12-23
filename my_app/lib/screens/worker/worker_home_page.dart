import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../availability_toggle.dart';
import '../../models.dart';
import '../../skill_widgets.dart';
import '../../theme.dart';
import '../skills_page.dart';
import 'job_requests_section.dart';

/// Worker home: the availability switch and the worker's skills, nothing else.
class WorkerHomePage extends StatelessWidget {
  const WorkerHomePage({super.key});

  Future<void> _setAvailable(BuildContext context, bool value) async {
    final app = context.app;
    final messenger = ScaffoldMessenger.of(context);
    final message = context.tr('availability_failed');
    final retry = context.tr('retry');
    if (await app.setAvailable(value) || app.availabilityBusy) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            message,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          action: SnackBarAction(
            label: retry,
            textColor: Colors.white,
            onPressed: () => app.setAvailable(value),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final skills = Skill.workerOptions.where(app.skills.contains).toList();
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                kSpaceL,
                kSpaceL,
                kSpaceL,
                kSpaceXL,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AvailabilityToggle(
                          value: app.available,
                          busy: app.availabilityBusy,
                          onChanged: (v) => _setAvailable(context, v),
                        ),
                        const SizedBox(height: kSpaceXL),
                        const JobRequestsSection(),
                        Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  context.tr('my_skills'),
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: kText,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: kSpaceM),
                            AddSkillButton(
                              label: context.tr('add_skills'),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const SkillsPage(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: kSpaceM),
                        if (skills.isEmpty)
                          Text(
                            context.tr('no_skills_yet'),
                            style: const TextStyle(fontSize: 16, color: kMuted),
                          ),
                      ],
                    ),
                  ),
                  if (skills.isNotEmpty)
                    SliverSkillGrid(
                      itemCount: skills.length,
                      itemBuilder: (context, i) => SkillCard(
                        skill: skills[i],
                        label: skills[i].label(app.language),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
