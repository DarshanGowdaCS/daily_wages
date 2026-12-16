import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets.dart';
import 'worker/worker_shell.dart';

class SkillsPage extends StatefulWidget {
  /// When [editing] is true the page is pushed from the profile and pops on save.
  const SkillsPage({super.key, this.editing = false});

  final bool editing;

  @override
  State<SkillsPage> createState() => _SkillsPageState();
}

class _SkillsPageState extends State<SkillsPage> {
  late final Set<Skill> _selected = {...context.app.skills};

  void _save() {
    final app = context.app;
    app.setSkills(_selected);
    if (widget.editing) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const WorkerShell()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.app.language;
    return Scaffold(
      appBar: topBar(context, context.tr('what_work')),
      body: ScreenBody(
        bottom: BigButton(
          label: widget.editing ? '✔ SAVE' : '${context.tr('next')} ➜',
          onPressed: _selected.isEmpty ? null : _save,
        ),
        children: [
          SmallText(context.tr('tap_skills'), center: true),
          TileGrid(
            columns: 3,
            spacing: 8,
            children: [
              for (final s in Skill.workerOptions)
                BigTile(
                  emoji: s.emoji,
                  label: s.label(lang),
                  selected: _selected.contains(s),
                  onTap: () => setState(() {
                    if (!_selected.add(s)) _selected.remove(s);
                  }),
                ),
            ],
          ),
          const VoiceButton(emoji: '🎤', size: 54),
        ],
      ),
    );
  }
}
