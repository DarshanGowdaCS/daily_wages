import 'package:material_ui/material_ui.dart';

import 'account_api.dart';
import 'app_state.dart';
import 'screens/role_page.dart';
import 'theme.dart';

String accountErrorText(BuildContext context, Object error) {
  final key = error is AccountApiException
      ? switch (error.error) {
          AccountError.unavailable => 'err_unavailable',
          AccountError.network => 'err_network',
          AccountError.sessionExpired => 'err_session',
          AccountError.invalidNumber => 'err_invalid_number',
          AccountError.invalidOtp => 'err_otp_invalid',
          AccountError.otpExpired => 'err_otp_expired',
          AccountError.tooManyAttempts => 'err_otp_attempts',
          AccountError.rateLimited => 'err_rate_limited',
          AccountError.roleConflict => 'err_role_conflict',
          AccountError.accountUnavailable => 'err_account_unavailable',
          AccountError.phoneInUse => 'err_phone_in_use',
          AccountError.gone => 'err_generic',
          AccountError.failed => 'err_generic',
        }
      : 'err_generic';
  return context.tr(key);
}

/// Message to show for [error], or null when it has already been handled:
/// an expired session logs the user out and returns to the first screen.
/// Do not touch the calling widget after a null result.
String? handleAccountError(BuildContext context, Object error) {
  if (error is AccountApiException &&
      error.error == AccountError.sessionExpired) {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final message = context.tr('err_session');
    context.app.signOut();
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const RolePage()),
      (route) => false,
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, content: Text(message)),
      );
    return null;
  }
  return accountErrorText(context, error);
}

/// Full-width primary button that shows a spinner while [loading].
class ActionButton extends StatelessWidget {
  const ActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: color ?? context.accent,
        minimumSize: const Size.fromHeight(52),
      ),
      onPressed: loading ? null : onPressed,
      child: loading
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: kMuted),
            )
          : Text(label, style: const TextStyle(fontSize: 16)),
    );
  }
}

/// Plain scaffold used by the account screens: white app bar, grey canvas.
class AccountScaffold extends StatelessWidget {
  const AccountScaffold({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: kText,
        shape: const Border(bottom: BorderSide(color: kBorder)),
        title: Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(kSpaceL),
          child: child,
        ),
      ),
    );
  }
}
