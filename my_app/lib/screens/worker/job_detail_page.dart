import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'jobs_page.dart';

class JobDetailPage extends StatelessWidget {
  const JobDetailPage({super.key, required this.job});

  final Job job;

  @override
  Widget build(BuildContext context) {
    final status = context.app.applicationFor(job)?.status;
    final (label, enabled) = switch (status) {
      null => ('✔ I WILL COME', true),
      ApplicationStatus.waiting => ('⏳ APPLIED – WAITING', false),
      ApplicationStatus.accepted => ('✔ ACCEPTED', false),
      ApplicationStatus.full => ('✖ JOB FULL', false),
    };

    return Scaffold(
      appBar: topBar(context, job.title, actions: const [VoiceAction()]),
      body: ScreenBody(
        children: [
          const MapPlaceholder(),
          AppCard(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Wage(formatRupees(job.wage), size: 30),
                  const Tag('per day'),
                ],
              ),
              _line('📍', job.address, extra: '(${job.distanceKm} km)'),
              _line('🕖', '${dayLabel(job.date)}, ${job.timeRange}'),
              if (job.lunch) _line('🍛', 'Lunch provided', bold: false),
              _line('👥', '${job.needed} workers needed', bold: false),
              Row(
                spacing: 6,
                children: [
                  const Text('🏢'),
                  Flexible(
                    child: Text(
                      '${job.business}${job.rating != null ? ' ⭐${job.rating}' : ''}',
                    ),
                  ),
                  if (job.verified) const Tag('✔ Verified'),
                ],
              ),
              Text.rich(
                const TextSpan(
                  children: [
                    TextSpan(text: '💵 Paid: '),
                    TextSpan(
                      text: 'Same day, cash/UPI',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
          BigButton(
            label: label,
            fontSize: 20,
            padding: 18,
            onPressed: enabled ? () => applyToJob(context, job) : null,
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: BigButton(
                  label: '📞 CALL',
                  color: kBlue,
                  onPressed: () => callBusiness(context, job.business),
                ),
              ),
              Expanded(
                child: BigButton(
                  label: '🧭 GO',
                  outlined: true,
                  onPressed: () =>
                      showSnack(context, '🧭 Directions: ${job.address}'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(String emoji, String text, {String? extra, bool bold = true}) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$emoji '),
          TextSpan(
            text: text,
            style: TextStyle(fontWeight: bold ? FontWeight.w800 : null),
          ),
          if (extra != null)
            TextSpan(
              text: ' $extra',
              style: const TextStyle(fontSize: 12, color: kMuted),
            ),
        ],
      ),
    );
  }
}
