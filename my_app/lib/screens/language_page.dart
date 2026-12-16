import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets.dart';
import 'role_page.dart';

class LanguagePage extends StatelessWidget {
  const LanguagePage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Scaffold(
      appBar: topBar(context, '🌐 Choose Language / भाषा चुनें'),
      body: ScreenBody(
        bottom: BigButton(
          label: '${context.tr('next')} ➜',
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const RolePage())),
        ),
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
                  selected: app.language == l,
                  onTap: () => app.setLanguage(l),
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
