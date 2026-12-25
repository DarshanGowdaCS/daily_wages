import 'package:material_ui/material_ui.dart';

import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';
import '../../widgets.dart';
import '../worker/worker_settings.dart';

class EditProfileScreen extends StatelessWidget {
  const EditProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final business = app.role == UserRole.business;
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
              if (!business) ...[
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
            ],
          ),
          if (!business && hint != null) ...[
            const SizedBox(height: kSpaceM),
            Text(hint, style: const TextStyle(fontSize: 14, color: kMuted)),
          ],
        ],
      ),
    );
  }
}
