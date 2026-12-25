import 'package:material_ui/material_ui.dart';

import '../account_ui.dart';
import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'role_page.dart';

/// First screen for someone new on this device. Picking a language applies it
/// at once; Continue moves on to choosing a role. Never shown to a returning
/// user, whose choice is already saved.
class LanguagePage extends StatefulWidget {
  const LanguagePage({super.key});

  @override
  State<LanguagePage> createState() => _LanguagePageState();
}

class _LanguagePageState extends State<LanguagePage> {
  static const _offered = [
    AppLanguage.english,
    AppLanguage.kannada,
    AppLanguage.hindi,
    AppLanguage.tamil,
    AppLanguage.telugu,
  ];

  late AppLanguage _selected = _offered.contains(context.app.language)
      ? context.app.language
      : AppLanguage.english;

  void _pick(AppLanguage language) {
    context.app.setLanguage(language);
    setState(() => _selected = language);
  }

  void _continue() {
    // Saves the default too when the user never tapped a card.
    context.app.setLanguage(_selected);
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const RolePage()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kSpaceL, kSpaceXL, kSpaceL, kSpaceL),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.tr('ob_lang_title'),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: kText,
                  ),
                ),
              ),
              const SizedBox(height: kSpaceM),
              Expanded(
                child: ListView.separated(
                  itemCount: _offered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (_, i) => _LanguageCard(
                    language: _offered[i],
                    selected: _offered[i] == _selected,
                    onTap: () => _pick(_offered[i]),
                  ),
                ),
              ),
              const SizedBox(height: kSpaceM),
              ActionButton(
                label: context.tr('ob_continue'),
                onPressed: _continue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LanguageCard extends StatelessWidget {
  const _LanguageCard({
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final AppLanguage language;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = context.accent;
    return Semantics(
      button: true,
      selected: selected,
      label: language.native,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? accent.withValues(alpha: 0.08) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusM),
          side: BorderSide(
            color: selected ? accent : kBorder,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(kRadiusM),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kSpaceM,
                vertical: 12,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          language.native,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: kText,
                          ),
                        ),
                        if (language.latin.isNotEmpty)
                          Text(
                            language.latin,
                            style: const TextStyle(
                              fontSize: 14,
                              color: kMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    color: selected ? accent : kGrey,
                    size: 28,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
