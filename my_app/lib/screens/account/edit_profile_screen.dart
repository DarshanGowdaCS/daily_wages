import 'package:material_ui/material_ui.dart';

import '../../account_ui.dart';
import '../../app_state.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';
import '../worker/worker_settings.dart';

/// Worker details that businesses see. Edits are kept on this device until a
/// profile API exists.
class EditProfileScreen extends StatelessWidget {
  const EditProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final hint = wageHint(app.mainSkill);
    return AccountScaffold(
      title: context.tr('edit_profile'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSection(
            title: context.tr('sec_personal'),
            children: [
              ProfileSettingsTile(
                icon: Icons.person_outline,
                title: context.tr('ep_name'),
                subtitle: app.workerName,
                onTap: () => editWorkerName(context),
              ),
              ProfileSettingsTile(
                icon: Icons.workspace_premium_outlined,
                title: context.tr('ep_experience'),
                subtitle: '${app.experienceYears} ${context.tr('years')}',
                onTap: () => editExperience(context),
              ),
              ProfileSettingsTile(
                icon: Icons.currency_rupee,
                title: context.tr('ep_wage'),
                subtitle: '₹${app.dailyRate}',
                onTap: () => editDailyRate(context),
              ),
              ProfileSettingsTile(
                icon: Icons.location_on_outlined,
                title: context.tr('ep_area'),
                subtitle: app.workerArea,
                onTap: () => editWorkerArea(context),
              ),
              ProfileSettingsTile(
                icon: Icons.social_distance_outlined,
                title: context.tr('ep_radius'),
                subtitle: '${app.workRadiusKm} km',
                onTap: () => editWorkRadius(context),
              ),
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: kSpaceM),
            Text(hint, style: const TextStyle(fontSize: 14, color: kMuted)),
          ],
        ],
      ),
    );
  }
}
