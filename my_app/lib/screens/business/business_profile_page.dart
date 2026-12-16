import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../theme.dart';
import '../../widgets.dart';
import '../delete_account_page.dart';
import '../session.dart';

class BusinessProfilePage extends StatelessWidget {
  const BusinessProfilePage({super.key});

  Future<void> _editName(BuildContext context) async {
    final app = context.app;
    final value = await askText(
      context,
      title: 'Business name',
      initial: app.businessName,
    );
    if (value != null) app.setBusinessName(value);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Scaffold(
      appBar: topBar(context, '🏢 Business Profile'),
      body: ScreenBody(
        children: [
          AppCard(
            crossAxisAlignment: CrossAxisAlignment.center,
            onTap: () => _editName(context),
            children: [
              const AvatarCircle(emoji: '🏗️', size: 80),
              Text(
                app.businessName,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SmallText('Owner: ${app.ownerName} • 📞 ${app.phone}'),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: '⭐ '),
                        TextSpan(
                          text: '${app.businessRating}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  const Tag('✔ Verified Business'),
                ],
              ),
              const SmallText('Tap to edit name'),
            ],
          ),
          AppCard(
            children: [
              InfoRow(label: '📢 Jobs posted', value: '${app.jobsPostedTotal}'),
              InfoRow(
                label: '👷 Workers hired',
                value: '${app.workersHiredTotal}',
              ),
              const InfoRow(label: '💵 On-time payment', value: '98%'),
            ],
          ),
          AppCard(
            children: [
              InfoRow(label: '📍 Address', value: app.businessAddress),
              const InfoRow(label: '🧾 GST / Shop ID', trailing: Tag('✔')),
            ],
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: BigButton(
                  label: '🌐 ${context.tr('language')}',
                  outlined: true,
                  onPressed: () => showLanguageSheet(context),
                ),
              ),
              Expanded(
                child: BigButton(
                  label: '🆘 ${context.tr('help')}',
                  outlined: true,
                  onPressed: () => showHelpDialog(context),
                ),
              ),
            ],
          ),
          BigButton(
            label: '🚪 ${context.tr('logout')}',
            color: kRed,
            outlined: true,
            onPressed: () => logOut(context),
          ),
          const DeleteAccountSection(),
        ],
      ),
    );
  }
}
