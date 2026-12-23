import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../widgets.dart';

Future<void> editWorkerName(BuildContext context) async {
  final app = context.app;
  final value = await askText(
    context,
    title: context.tr('ep_name'),
    initial: app.workerName,
  );
  if (value != null) app.setWorkerName(value);
}

Future<void> editDailyRate(BuildContext context) async {
  final app = context.app;
  final value = await askText(
    context,
    title: 'Expected daily wage (₹)',
    initial: '${app.dailyRate}',
    keyboardType: TextInputType.number,
  );
  final rate = int.tryParse(value ?? '');
  if (rate != null && rate > 0) app.setDailyRate(rate);
}

Future<void> editWorkerArea(BuildContext context) async {
  final app = context.app;
  final value = await askText(
    context,
    title: 'My area (village / locality)',
    initial: app.workerArea,
  );
  if (value != null) app.setWorkerArea(value);
}

Future<void> editExperience(BuildContext context) async {
  final app = context.app;
  final value = await askText(
    context,
    title: 'Years of experience',
    initial: '${app.experienceYears}',
    keyboardType: TextInputType.number,
  );
  final years = int.tryParse(value ?? '');
  if (years != null) app.setExperience(years);
}

void editWorkRadius(BuildContext context) {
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
              Text(
                ctx.tr('ep_radius'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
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

/// Wage hint for the worker's main skill.
String? wageHint(Skill? skill) {
  if (skill == null) return null;
  final (lo, hi) = skill.marketRate;
  return 'Usual rate for ${skill.en}: ${formatRupees(lo)}–${formatRupees(hi)}';
}
