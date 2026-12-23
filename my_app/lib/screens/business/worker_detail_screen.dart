import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'contact_worker.dart';
import 'worker_card.dart';

/// What the business may know about one worker before contacting them: no
/// phone number and no address. The number only comes from Contact, after the
/// server has checked the subscription and the worker's consent.
class WorkerDetailScreen extends StatefulWidget {
  const WorkerDetailScreen({
    super.key,
    required this.worker,
    required this.wanted,
  });

  final AvailableWorker worker;

  /// The skills the business searched for.
  final List<Skill> wanted;

  @override
  State<WorkerDetailScreen> createState() => _WorkerDetailScreenState();
}

class _WorkerDetailScreenState extends State<WorkerDetailScreen> {
  late final List<Skill> _matched;

  @override
  void initState() {
    super.initState();
    final matched = widget.worker.matching(widget.wanted);
    _matched = matched.isEmpty ? [widget.worker.skill] : matched;
  }

  @override
  Widget build(BuildContext context) {
    final worker = widget.worker;
    final language = context.app.language;
    final distance = approximateDistance(context, worker.distanceKm);
    final available = context.tr(
      worker.availableToday ? 'available' : 'not_available',
    );
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: topBar(context, context.tr('worker_details')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kSpaceL),
          children: [
            Center(child: ProfileAvatar(imageUrl: worker.avatarUrl, size: 104)),
            const SizedBox(height: kSpaceM),
            Semantics(
              header: true,
              child: Text(
                worker.name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: kText,
                ),
              ),
            ),
            const SizedBox(height: kSpaceS),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: kSpaceM,
              runSpacing: 4,
              children: [
                _Fact(
                  icon: worker.availableToday
                      ? Icons.check_circle
                      : Icons.pause_circle_outline,
                  text: available,
                  color: worker.availableToday ? kGreenDark : kMuted,
                  bold: true,
                ),
                _Fact(
                  icon: Icons.place_outlined,
                  text: distance,
                  color: kMuted,
                ),
              ],
            ),
            const SizedBox(height: kSpaceL),
            Semantics(
              header: true,
              child: Text(
                context.tr('selected_skills'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: kMuted,
                ),
              ),
            ),
            const SizedBox(height: kSpaceS),
            Wrap(
              spacing: kSpaceS,
              runSpacing: kSpaceS,
              children: [
                for (final s in _matched)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: kBlueLight,
                      borderRadius: BorderRadius.circular(32),
                    ),
                    child: Text(
                      s.label(language),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.accent,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: kSpaceL),
            ContactButton(worker: worker),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.text,
    required this.color,
    this.bold = false,
  });

  final IconData icon;
  final String text;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 16,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }
}
