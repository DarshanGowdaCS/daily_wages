import 'package:material_ui/material_ui.dart';

import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';
import '../../widgets.dart';
import '../worker/worker_settings.dart';
import 'profile_photo.dart';

class EditProfileScreen extends StatelessWidget {
  const EditProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final business = app.role == UserRole.business;
    return AccountScaffold(
      title: context.tr('edit_profile'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: ProfileAvatar(
              imageUrl: app.avatarUrl,
              size: 104,
              onEdit: () => changeProfilePhoto(context),
            ),
          ),
          const SizedBox(height: kSpaceL),
          SettingsSection(
            title: context.tr('sec_personal'),
            children: [
              ProfileSettingsTile(
                icon: Icons.person_outline,
                title: context.tr('ep_name'),
                subtitle: business ? app.businessName : app.workerName,
                onTap: business
                    ? () async {
                        final value = await askText(
                          context,
                          title: context.tr('ep_name'),
                          initial: app.businessName,
                        );
                        if (value != null) app.setBusinessName(value);
                      }
                    : () => editWorkerName(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
