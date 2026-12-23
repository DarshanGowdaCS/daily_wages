import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';
import '../account/change_phone_screen.dart';
import '../account/delete_account_screen.dart';
import '../account/edit_profile_screen.dart';
import '../account/help_support_screen.dart';
import '../account/language_selection_screen.dart';
import '../account/privacy_consent_screen.dart';
import '../account/privacy_policy_screen.dart';
import '../account/profile_photo.dart';
import '../session.dart';

/// Worker profile: picture and name on top, then settings in three groups.
class WorkerProfilePage extends StatelessWidget {
  const WorkerProfilePage({super.key});

  void _open(BuildContext context, Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            kSpaceL,
            kSpaceL,
            kSpaceL,
            kSpaceXL,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ProfileHeader(
                name: app.workerName,
                phone: app.phone,
                imageUrl: app.avatarUrl,
                onEditPhoto: () => changeProfilePhoto(context),
                onEditProfile: () => _open(context, const EditProfileScreen()),
              ),
              const SizedBox(height: kSpaceXL),
              SettingsSection(
                title: context.tr('sec_personal'),
                children: [
                  ProfileSettingsTile(
                    icon: Icons.person_outline,
                    title: context.tr('edit_profile'),
                    onTap: () => _open(context, const EditProfileScreen()),
                  ),
                  ProfileSettingsTile(
                    icon: Icons.phone_iphone,
                    title: context.tr('change_mobile'),
                    onTap: () => _open(context, const ChangePhoneScreen()),
                  ),
                  ProfileSettingsTile(
                    icon: Icons.language,
                    title: context.tr('change_language'),
                    subtitle: app.language.native,
                    onTap: () =>
                        _open(context, const LanguageSelectionScreen()),
                  ),
                ],
              ),
              const SizedBox(height: kSpaceL),
              SettingsSection(
                title: context.tr('sec_privacy'),
                children: [
                  ProfileSettingsTile(
                    icon: Icons.description_outlined,
                    title: context.tr('privacy_policy'),
                    onTap: () => _open(context, const PrivacyPolicyScreen()),
                  ),
                  ProfileSettingsTile(
                    icon: Icons.shield_outlined,
                    title: context.tr('manage_privacy'),
                    onTap: () => _open(context, const PrivacyConsentScreen()),
                  ),
                  ProfileSettingsTile(
                    icon: Icons.delete_outline,
                    title: context.tr('delete_account'),
                    destructive: true,
                    onTap: () => _open(context, const DeleteAccountScreen()),
                  ),
                ],
              ),
              const SizedBox(height: kSpaceL),
              SettingsSection(
                title: context.tr('sec_account'),
                children: [
                  ProfileSettingsTile(
                    icon: Icons.help_outline,
                    title: context.tr('help_support'),
                    onTap: () => _open(context, const HelpSupportScreen()),
                  ),
                  ProfileSettingsTile(
                    icon: Icons.logout,
                    title: context.tr('log_out'),
                    destructive: true,
                    onTap: () => logOut(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
