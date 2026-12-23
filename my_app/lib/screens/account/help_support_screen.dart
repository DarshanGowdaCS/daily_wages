import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../privacy_config.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'request_sheet.dart';

/// Contact, problem reports, privacy grievances and a few common answers.
class HelpSupportScreen extends StatelessWidget {
  const HelpSupportScreen({super.key});

  Future<void> _contact(BuildContext context) async {
    final email = kSupportContacts.email;
    final phone = kSupportContacts.phone;
    final uri = email != null
        ? Uri(scheme: 'mailto', path: email)
        : phone != null
        ? Uri(scheme: 'tel', path: phone)
        : null;
    if (uri == null) {
      showSnack(context, context.tr('hs_no_contact'));
      return;
    }
    final message = context.tr('err_generic');
    try {
      if (await launchUrl(uri) || !context.mounted) return;
    } on Object {
      if (!context.mounted) return;
    }
    showSnack(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app.accountApi;
    return AccountScaffold(
      title: context.tr('help_support'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSection(
            title: '',
            children: [
              ProfileSettingsTile(
                icon: Icons.support_agent_outlined,
                title: context.tr('hs_contact'),
                onTap: () => _contact(context),
              ),
              ProfileSettingsTile(
                icon: Icons.bug_report_outlined,
                title: context.tr('hs_report'),
                onTap: () => showRequestSheet(
                  context,
                  title: context.tr('hs_report'),
                  info: context.tr('hs_report_info'),
                  onSubmit: api.submitSupportReport,
                ),
              ),
              ProfileSettingsTile(
                icon: Icons.privacy_tip_outlined,
                title: context.tr('hs_grievance'),
                onTap: () => showRequestSheet(
                  context,
                  title: context.tr('hs_grievance'),
                  info: context.tr('rq_grievance_info'),
                  onSubmit: (m) => api.submitPrivacyRequest(
                    PrivacyRequestType.grievance,
                    message: m,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: kSpaceL),
          Padding(
            padding: const EdgeInsets.fromLTRB(kSpaceS, 0, kSpaceS, kSpaceS),
            child: Semantics(
              header: true,
              child: Text(
                context.tr('hs_faq'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: kMuted,
                ),
              ),
            ),
          ),
          Material(
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(kRadiusM),
              side: const BorderSide(color: kBorder),
            ),
            child: Column(
              children: [
                for (var i = 1; i <= 3; i++)
                  ExpansionTile(
                    shape: const Border(),
                    collapsedShape: const Border(),
                    tilePadding: const EdgeInsets.symmetric(
                      horizontal: kSpaceM,
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(
                      kSpaceM,
                      0,
                      kSpaceM,
                      kSpaceM,
                    ),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    title: Text(
                      context.tr('faq${i}_q'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: kText,
                      ),
                    ),
                    children: [
                      Text(
                        context.tr('faq${i}_a'),
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          color: kMuted,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
