import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';
import 'delete_account_screen.dart';
import 'privacy_policy_screen.dart';
import 'request_sheet.dart';

/// What the user has agreed to and how to act on their data. Withdrawing a
/// choice here never deletes the account.
class PrivacyConsentScreen extends StatefulWidget {
  const PrivacyConsentScreen({super.key});

  @override
  State<PrivacyConsentScreen> createState() => _PrivacyConsentScreenState();
}

class _PrivacyConsentScreenState extends State<PrivacyConsentScreen> {
  bool _busy = false;

  Future<void> _setContactSharing(bool value) async {
    final app = context.app;
    final messenger = ScaffoldMessenger.of(context);
    final saved = context.tr('pc_saved');
    setState(() => _busy = true);
    try {
      await app.accountApi.setConsent(
        ConsentKind.contactSharing,
        granted: value,
      );
      app.setAllowContactSharing(value);
      if (mounted) setState(() => _busy = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(behavior: SnackBarBehavior.floating, content: Text(saved)),
        );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final message = handleAccountError(context, e);
      if (message == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(behavior: SnackBarBehavior.floating, content: Text(message)),
        );
    }
  }

  void _request(
    PrivacyRequestType type, {
    required String title,
    required String info,
    bool askMessage = true,
  }) {
    final api = context.app.accountApi;
    showRequestSheet(
      context,
      title: title,
      info: info,
      askMessage: askMessage,
      onSubmit: (message) => api.submitPrivacyRequest(
        type,
        message: message.isEmpty ? null : message,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return AccountScaffold(
      title: context.tr('manage_privacy'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('pc_intro'),
            style: const TextStyle(fontSize: 16, height: 1.4, color: kText),
          ),
          const SizedBox(height: kSpaceL),
          _InfoCard(
            title: context.tr('pc_needed_h'),
            body: context.tr(
              app.role == UserRole.business
                  ? 'pc_needed_business'
                  : 'pc_needed',
            ),
          ),
          if (app.role == UserRole.worker) ...[
            const SizedBox(height: kSpaceL),
            _Section(
              title: context.tr('pc_choices_h'),
              child: Padding(
                padding: const EdgeInsets.all(kSpaceM),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('pc_contact_t'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: kText,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.tr('pc_contact_d'),
                            style: const TextStyle(fontSize: 14, color: kMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: kSpaceM),
                    Semantics(
                      label: context.tr('pc_contact_t'),
                      child: Switch(
                        value: app.allowContactSharing,
                        onChanged: _busy ? null : _setContactSharing,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: kSpaceL),
          SettingsSection(
            title: context.tr('pc_rights_h'),
            children: [
              ProfileSettingsTile(
                icon: Icons.description_outlined,
                title: context.tr('privacy_policy'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PrivacyPolicyScreen(),
                  ),
                ),
              ),
              ProfileSettingsTile(
                icon: Icons.download_outlined,
                title: context.tr('pc_access'),
                onTap: () => _request(
                  PrivacyRequestType.access,
                  title: context.tr('pc_access'),
                  info: context.tr('rq_access_info'),
                  askMessage: false,
                ),
              ),
              ProfileSettingsTile(
                icon: Icons.edit_note_outlined,
                title: context.tr('pc_correct'),
                onTap: () => _request(
                  PrivacyRequestType.correction,
                  title: context.tr('pc_correct'),
                  info: context.tr('rq_correct_info'),
                ),
              ),
              ProfileSettingsTile(
                icon: Icons.flag_outlined,
                title: context.tr('pc_grievance'),
                onTap: () => _request(
                  PrivacyRequestType.grievance,
                  title: context.tr('pc_grievance'),
                  info: context.tr('rq_grievance_info'),
                ),
              ),
              ProfileSettingsTile(
                icon: Icons.delete_outline,
                title: context.tr('delete_account'),
                destructive: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DeleteAccountScreen(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(kSpaceS, 0, kSpaceS, kSpaceS),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: kMuted,
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(kRadiusM),
            border: Border.all(color: kBorder),
          ),
          child: child,
        ),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: title,
      child: Padding(
        padding: const EdgeInsets.all(kSpaceM),
        child: Text(
          body,
          style: const TextStyle(fontSize: 15, height: 1.4, color: kText),
        ),
      ),
    );
  }
}
