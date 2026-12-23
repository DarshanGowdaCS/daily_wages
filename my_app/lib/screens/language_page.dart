import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets.dart';
import 'session.dart';

/// Shown once after the first login. Tapping a language saves it and opens home.
class LanguagePage extends StatelessWidget {
  const LanguagePage({super.key});

  void _choose(BuildContext context, AppLanguage language) {
    final app = context.app..setLanguage(language);
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => homeFor(app.role)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: topBar(context, '🌐 Choose Language / भाषा चुनें'),
      body: ScreenBody(
        children: [
          const VoiceButton(),
          const SmallText('Tap to hear in your language', center: true),
          TileGrid(
            columns: 2,
            children: [
              for (final l in AppLanguage.values)
                BigTile(
                  emoji: '',
                  label: l.native,
                  sub: l.latin.isEmpty ? ' ' : l.latin,
                  onTap: () => _choose(context, l),
                  verticalPadding: 18,
                  labelSize: 17,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
