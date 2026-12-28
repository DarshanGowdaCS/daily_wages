import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';
import '../account/common_profile_screen.dart';
import 'my_subscription_page.dart';
import 'notifications_page.dart';
import 'subscription_page.dart';

class BusinessProfilePage extends StatefulWidget {
  const BusinessProfilePage({super.key, required this.onSwitchTab});

  final ValueChanged<int> onSwitchTab;

  @override
  State<BusinessProfilePage> createState() => _BusinessProfilePageState();
}

class _BusinessProfilePageState extends State<BusinessProfilePage> {
  late Future<void> _status;

  @override
  void initState() {
    super.initState();
    _status = AppScope.read(context).refreshSubscription();
    // The inbox is secondary; the last one stays when the server is away.
    AppScope.read(context).refreshInbox().ignore();
  }

  void _retry() {
    final status = AppScope.read(context).refreshSubscription();
    setState(() {
      _status = status;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return CommonProfileScreen(
      roleSection: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSection(
            title: context.tr('subscription'),
            children: [
              FutureBuilder<void>(
                future: _status,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(kSpaceL),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    return ProfileSettingsTile(
                      icon: Icons.error_outline,
                      title: context.tr('profile_sub_error'),
                      subtitle: context.tr('try_again'),
                      onTap: _retry,
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.all(kSpaceM),
                    child: SubscriptionSummaryCard(
                      onAction: () => widget.onSwitchTab(1),
                    ),
                  );
                },
              ),
              ProfileSettingsTile(
                icon: Icons.workspace_premium_outlined,
                title: context.tr('profile_plans'),
                onTap: () => widget.onSwitchTab(1),
              ),
              ProfileSettingsTile(
                icon: Icons.receipt_long_outlined,
                title: context.tr('my_subscription'),
                subtitle: context.tr('pay_history'),
                onTap: () async {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const MySubscriptionPage(),
                    ),
                  );
                  if (mounted) _retry();
                },
              ),
              ProfileSettingsTile(
                icon: Icons.notifications_none,
                title: context.tr('notifications'),
                subtitle: app.inbox.unread > 0
                    ? context
                          .tr('notif_unread')
                          .replaceAll('{n}', '${app.inbox.unread}')
                    : null,
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const NotificationsPage(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: kSpaceL),
          SettingsSection(
            title: context.tr('profile_business_details'),
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(context.tr('profile_owner')),
                subtitle: Text(app.ownerName),
              ),
              ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: Text(context.tr('profile_address')),
                subtitle: Text(app.businessAddress),
              ),
              ListTile(
                leading: const Icon(Icons.star_outline),
                title: Text(context.tr('profile_rating')),
                subtitle: Text('${app.businessRating}'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
