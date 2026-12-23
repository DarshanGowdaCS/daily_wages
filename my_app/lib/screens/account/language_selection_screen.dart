import 'package:material_ui/material_ui.dart';

import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';

/// Language list in native script. A tap applies and saves the language at
/// once; no restart or logout.
class LanguageSelectionScreen extends StatelessWidget {
  const LanguageSelectionScreen({super.key});

  static const _order = [
    AppLanguage.english,
    AppLanguage.kannada,
    AppLanguage.hindi,
    AppLanguage.tamil,
    AppLanguage.telugu,
    AppLanguage.marathi,
    AppLanguage.bengali,
    AppLanguage.gujarati,
  ];

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return AccountScaffold(
      title: context.tr('change_language'),
      child: SettingsSection(
        title: '',
        children: [
          for (final l in _order)
            _LanguageRow(
              language: l,
              selected: app.language == l,
              onTap: () => app.setLanguage(l),
            ),
        ],
      ),
    );
  }
}

class _LanguageRow extends StatelessWidget {
  const _LanguageRow({
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final AppLanguage language;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: kSpaceM),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        language.native,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: selected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: kText,
                        ),
                      ),
                      if (language.latin.isNotEmpty)
                        Text(
                          language.latin,
                          style: const TextStyle(fontSize: 13, color: kMuted),
                        ),
                    ],
                  ),
                ),
                if (selected)
                  const Icon(Icons.check_circle, color: kBlue)
                else
                  const Icon(Icons.circle_outlined, color: kGrey),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
