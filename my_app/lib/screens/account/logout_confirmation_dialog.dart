import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../theme.dart';

/// Asks before ending the session. Resolves true when the user confirms.
class LogoutConfirmationDialog extends StatelessWidget {
  const LogoutConfirmationDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        context.tr('lo_title'),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      content: Text(context.tr('lo_body')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.tr('cancel')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kRed),
          onPressed: () => Navigator.pop(context, true),
          child: Text(context.tr('log_out')),
        ),
      ],
    );
  }
}

Future<bool> showLogoutConfirmation(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => const LogoutConfirmationDialog(),
  );
  return result ?? false;
}
