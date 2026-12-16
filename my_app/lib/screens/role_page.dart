import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'login_page.dart';

class RolePage extends StatelessWidget {
  const RolePage({super.key});

  void _choose(BuildContext context, UserRole role) {
    context.app.setRole(role);
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const LoginPage()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: topBar(context, 'Who are you?'),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 18,
            children: [
              BigTile(
                emoji: '👷',
                emojiSize: 70,
                label: 'I WANT WORK',
                labelSize: 24,
                sub: 'मुझे काम चाहिए',
                selected: true,
                borderColor: kBlue,
                verticalPadding: 30,
                onTap: () => _choose(context, UserRole.worker),
              ),
              BigTile(
                emoji: '🏢',
                emojiSize: 70,
                label: 'I NEED WORKERS',
                labelSize: 24,
                sub: 'मुझे मज़दूर चाहिए',
                selected: true,
                borderColor: kBlue,
                verticalPadding: 30,
                onTap: () => _choose(context, UserRole.business),
              ),
              const VoiceButton(size: 56),
            ],
          ),
        ),
      ),
    );
  }
}
