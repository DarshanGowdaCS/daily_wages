import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';
import '../delete_account_page.dart';
import '../session.dart';
import '../skills_page.dart';
import 'money_page.dart';

class WorkerProfilePage extends StatelessWidget {
  const WorkerProfilePage({super.key});

  Future<void> _editName(BuildContext context) async {
    final app = context.app;
    final value = await askText(
      context,
      title: 'Your name',
      initial: app.workerName,
    );
    if (value != null) app.setWorkerName(value);
  }

  Future<void> _editRate(BuildContext context) async {
    final app = context.app;
    final value = await askText(
      context,
      title: 'My daily rate (₹)',
      initial: '${app.dailyRate}',
      keyboardType: TextInputType.number,
    );
    final rate = int.tryParse(value ?? '');
    if (rate != null && rate > 0) app.setDailyRate(rate);
  }

  void _editRadius(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: ctx.app,
        builder: (ctx, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '📍 Work area',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                Wage('${ctx.app.workRadiusKm} km', size: 32),
                Slider(
                  min: 2,
                  max: 30,
                  divisions: 28,
                  value: ctx.app.workRadiusKm.toDouble(),
                  label: '${ctx.app.workRadiusKm} km',
                  onChanged: (v) => ctx.app.setWorkRadius(v.round()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Scaffold(
      appBar: topBar(context, '👤 My Profile'),
      body: ScreenBody(
        children: [
          AppCard(
            crossAxisAlignment: CrossAxisAlignment.center,
            onTap: () => _editName(context),
            children: [
              const AvatarCircle(size: 80),
              Text(
                app.workerName,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SmallText('📞 ${app.phone}'),
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: '⭐⭐⭐⭐☆ '),
                    TextSpan(
                      text: '${app.workerRating}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    TextSpan(text: ' (${app.workerJobsDone} jobs)'),
                  ],
                ),
              ),
              const SmallText('Tap to edit name'),
            ],
          ),
          AppCard(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'My Skills',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SkillsPage(editing: true),
                      ),
                    ),
                    child: const Text('✏ EDIT'),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in app.skills)
                    Pill(
                      label: '${s.emoji} ${s.label(app.language)}',
                      selected: true,
                    ),
                ],
              ),
            ],
          ),
          AppCard(
            children: [
              InfoRow(
                label: '💵 My daily rate',
                value: formatRupees(app.dailyRate),
                onTap: () => _editRate(context),
              ),
              InfoRow(
                label: '📍 Work area',
                value: '${app.workRadiusKm} km',
                onTap: () => _editRadius(context),
              ),
              const InfoRow(label: '🪪 Aadhaar verified', trailing: Tag('✔')),
            ],
          ),
          BigButton(
            label: '💰 ${context.tr('my_money')}',
            outlined: true,
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const MoneyPage())),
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
                  label: '🔔 ${context.tr('alerts')}',
                  outlined: true,
                  onPressed: () => showAlertsSheet(context),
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
