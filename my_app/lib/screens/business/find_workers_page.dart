import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';

class FindWorkersPage extends StatefulWidget {
  const FindWorkersPage({super.key});

  @override
  State<FindWorkersPage> createState() => _FindWorkersPageState();
}

class _FindWorkersPageState extends State<FindWorkersPage> {
  Skill? _skill = Skill.mason;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final workers =
        app.availableWorkers
            .where((w) => _skill == null || w.skill == _skill)
            .toList()
          ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));

    return Scaffold(
      appBar: topBar(context, '👥 Available Workers Now'),
      body: ScreenBody(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final s in Skill.jobOptions.where((s) => s != Skill.other))
                  Pill(
                    label: '${s.emoji} ${s.label(app.language)}',
                    selected: _skill == s,
                    onTap: () =>
                        setState(() => _skill = _skill == s ? null : s),
                  ),
              ],
            ),
          ),
          if (workers.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: SmallText('No workers available right now', center: true),
            ),
          for (final w in workers) _WorkerCard(worker: w),
        ],
      ),
    );
  }
}

class _WorkerCard extends StatelessWidget {
  const _WorkerCard({required this.worker});

  final AvailableWorker worker;

  @override
  Widget build(BuildContext context) {
    final w = worker;
    return AppCard(
      children: [
        Row(
          spacing: 10,
          children: [
            const AvatarCircle(),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        w.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      w.freeToday
                          ? const Tag('🟢 Free today')
                          : const Tag('Tomorrow', kind: TagKind.yellow),
                    ],
                  ),
                  SmallText(
                    '${w.skill.emoji} ${w.skill.en} • ⭐${w.rating} • ${w.distanceKm} km',
                  ),
                ],
              ),
            ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Wage('${formatRupees(w.rate)}/day', size: 18),
            Row(
              spacing: 8,
              children: [
                BigButton(
                  label: w.invited ? 'INVITED ✔' : 'INVITE',
                  padding: 8,
                  outlined: w.invited,
                  onPressed: () {
                    context.app.toggleInvite(w);
                    if (w.invited) {
                      showSnack(context, '✔ Invitation sent to ${w.name}');
                    }
                  },
                ),
                BigButton(
                  label: '📞',
                  color: kBlue,
                  padding: 8,
                  onPressed: () => showSnack(context, '📞 Calling ${w.name}…'),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
