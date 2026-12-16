import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'role_page.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
];

String formatDeadline(DateTime d) =>
    '${d.day} ${_months[d.month - 1]} ${d.year}, '
    '${formatTime(TimeOfDay.fromDateTime(d))}';

/// Consent and confirmation screen for permanently deleting the account.
class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage({super.key});

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  bool _agreed = false;

  Future<void> _delete() async {
    final app = context.app;
    final ok = await confirm(
      context,
      title: 'Delete my account?',
      message:
          'Your account will be permanently deleted after 48 hours. '
          'You will be logged out now.',
      yes: 'DELETE',
      color: kRed,
    );
    if (!ok || !mounted) return;
    app.requestDeletion();
    final deadline = formatDeadline(app.deletionScheduledAt!);
    app.signOut();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const RolePage()),
      (route) => false,
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
          content: Text(
            'Deletion scheduled for $deadline. '
            'Log in before then to cancel.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final isBusiness = app.role == UserRole.business;
    final deleted = isBusiness
        ? const [
            'Business name, owner name, address and phone number',
            'Jobs you posted and your hiring history',
            'Ratings and reviews you gave',
          ]
        : const [
            'Your name, phone number and profile',
            'Skills, daily rate and work area',
            'Job applications and attendance history',
            'Ratings and reviews you received',
          ];
    return Scaffold(
      appBar: topBar(context, '🗑️ Delete my account'),
      body: ScreenBody(
        bottom: BigButton(
          label: '🗑️ DELETE MY ACCOUNT',
          color: kRed,
          onPressed: _agreed ? _delete : null,
        ),
        children: [
          AppCard(
            borderColor: kRed,
            children: [
              const Text(
                'Please read before you delete',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
              const SmallText(
                'This is permanent. After 48 hours we cannot get your '
                'account back.',
              ),
            ],
          ),
          AppCard(
            children: [
              const Text(
                'What will be deleted',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              for (final item in deleted) SmallText('• $item'),
            ],
          ),
          AppCard(
            children: [
              const Text(
                'What we may keep',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SmallText(
                '• Payment and transaction records, only for as long as '
                'Indian law (tax, accounting and IT rules) requires.',
              ),
              const SmallText(
                '• Information needed to resolve a dispute, complaint or '
                'fraud investigation, or to follow a legal order.',
              ),
              const SmallText(
                'Kept records are not used for anything else and are '
                'erased once the legal period ends.',
              ),
            ],
          ),
          AppCard(
            children: [
              const Text(
                'Before you go',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              if (isBusiness)
                const SmallText(
                  '• Your open jobs will be closed. Please pay any '
                  'pending wages first.',
                )
              else
                const SmallText(
                  '• Unpaid wages are still owed to you. Report them '
                  'under My Money before deleting.',
                ),
              const SmallText(
                '• 48-hour window: log in again within 48 hours and choose '
                'Cancel deletion to keep your account.',
              ),
              const SmallText(
                '• After 48 hours your data is removed from our database '
                'and backups.',
              ),
            ],
          ),
          AppCard(
            color: const Color(0xFFFFF7E6),
            children: [
              const Text(
                'Your consent',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SmallText(
                'Under the Digital Personal Data Protection Act, 2023 you '
                'have the right to withdraw consent and ask us to erase '
                'your personal data. By deleting, you ask us to erase your '
                'data as described above and understand that some records '
                'may be kept as required by law. For any complaint, use '
                'Help in the app to reach our grievance officer.',
              ),
              CheckboxListTile(
                key: const Key('delete_consent'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _agreed,
                activeColor: kRed,
                onChanged: (v) => setState(() => _agreed = v ?? false),
                title: const Text(
                  'I have read this and I agree to delete my account '
                  'permanently.',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Entry on the profile page that opens the delete-account screen.
class DeleteAccountSection extends StatelessWidget {
  const DeleteAccountSection({super.key});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const DeleteAccountPage()),
      ),
      style: TextButton.styleFrom(foregroundColor: kRed),
      child: const Text(
        '🗑️ Delete my account',
        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
    );
  }
}
