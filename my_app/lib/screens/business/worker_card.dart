import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';

/// "Under 1 km", "About 2.5 km": rounded so it never implies an exact spot.
String approximateDistance(BuildContext context, double km) {
  if (km < 1) return context.tr('distance_under_1');
  final rounded = km < 10 ? (km * 2).round() / 2 : km.roundToDouble();
  final text = rounded == rounded.roundToDouble()
      ? '${rounded.round()}'
      : rounded.toStringAsFixed(1);
  return context.tr('distance_about').replaceAll('{n}', text);
}

/// Picture, name, the skills that matched the search, rough distance,
/// availability and View Details.
class WorkerCard extends StatelessWidget {
  const WorkerCard({
    super.key,
    required this.worker,
    required this.wanted,
    required this.onViewDetails,
  });

  final AvailableWorker worker;

  /// The skills the business searched for.
  final List<Skill> wanted;
  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    final matched = worker.matching(wanted);
    final language = context.app.language;
    final skill = (matched.isEmpty ? [worker.skill] : matched)
        .map((s) => s.label(language))
        .join(' • ');
    final distance = approximateDistance(context, worker.distanceKm);
    final available = context.tr('available');
    return Container(
      padding: const EdgeInsets.all(kSpaceM),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(kRadiusM),
        border: Border.all(color: kBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: '${worker.name}, $skill, $distance, $available',
            child: ExcludeSemantics(
              child: Row(
                children: [
                  ProfileAvatar(imageUrl: worker.avatarUrl, size: 64),
                  const SizedBox(width: kSpaceM),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          worker.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: kText,
                          ),
                        ),
                        Text(
                          skill,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, color: kText),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: kSpaceM,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _IconText(
                              icon: Icons.place_outlined,
                              text: distance,
                              color: kMuted,
                            ),
                            _IconText(
                              icon: Icons.check_circle,
                              text: available,
                              color: kGreenDark,
                              bold: true,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: kSpaceM),
          Semantics(
            button: true,
            label: '${context.tr('view_details')}, ${worker.name}',
            excludeSemantics: true,
            onTap: onViewDetails,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: context.accent,
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: onViewDetails,
              child: Text(
                context.tr('view_details'),
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconText extends StatelessWidget {
  const _IconText({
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
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 14,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}
