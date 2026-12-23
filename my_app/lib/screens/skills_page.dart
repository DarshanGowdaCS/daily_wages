import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../skill_widgets.dart';
import '../theme.dart';
import '../widgets.dart';

/// Image grid where the worker picks any number of skills and saves once.
class SkillsPage extends StatefulWidget {
  const SkillsPage({super.key});

  @override
  State<SkillsPage> createState() => _SkillsPageState();
}

class _SkillsPageState extends State<SkillsPage> {
  late final Set<Skill> _selected = {...context.app.skills};
  bool _saving = false;
  static final _options = Skill.workerOptions;

  Future<void> _save() async {
    if (_selected.isEmpty) {
      showSnack(context, context.tr('select_one_skill'));
      return;
    }
    setState(() => _saving = true);
    final ok = await context.app.saveSkills({..._selected});
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _saving = false);
      showSnack(context, context.tr('save_failed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.app.language;
    return Scaffold(
      appBar: topBar(context, context.tr('select_skills')),
      body: ScreenBody.slivers(
        bottom: BigButton(
          label: context.tr('save_skills'),
          onPressed: _saving ? null : _save,
        ),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(kSpaceS),
            sliver: SliverSkillGrid(
              itemCount: _options.length,
              itemBuilder: (context, i) {
                final s = _options[i];
                return SkillCard(
                  skill: s,
                  label: s.label(lang),
                  selected: _selected.contains(s),
                  onTap: () => setState(() {
                    if (!_selected.add(s)) _selected.remove(s);
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
