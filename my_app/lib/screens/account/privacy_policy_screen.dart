import 'package:material_ui/material_ui.dart';

import '../../account_ui.dart';
import '../../app_state.dart';
import '../../privacy_config.dart';
import '../../theme.dart';

/// Plain-language privacy notice. Text only; it asks for nothing.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final contact =
        kSupportContacts.grievanceEmail ?? context.tr('pp_contact_none');
    return AccountScaffold(
      title: context.tr('privacy_policy'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('pp_intro'),
            style: const TextStyle(fontSize: 16, height: 1.4, color: kText),
          ),
          for (final k in const [
            'collect',
            'why',
            'use',
            'share',
            'keep',
            'rights',
          ])
            _Block(heading: context.tr('pp_${k}_h'), body: context.tr('pp_$k')),
          _Block(heading: context.tr('pp_contact_h'), body: contact),
        ],
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.heading, required this.body});

  final String heading;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: kSpaceL),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              heading,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: kText,
              ),
            ),
          ),
          const SizedBox(height: kSpaceS),
          Text(
            body,
            style: const TextStyle(fontSize: 15, height: 1.45, color: kText),
          ),
        ],
      ),
    );
  }
}
