import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import 'account/logout_confirmation_dialog.dart';
import 'business/business_shell.dart';
import 'language_page.dart';
import 'role_page.dart';
import 'worker/worker_shell.dart';

Widget homeFor(UserRole? role) =>
    role == UserRole.business ? const BusinessShell() : const WorkerShell();

/// Where a signed-in user lands: the language picker until a language has
/// been chosen, then the home screen of their role.
Widget screenAfterLogin(AppState app) =>
    app.languageSelected ? homeFor(app.role) : const LanguagePage();

/// Confirms, ends the session on the server (best effort), then clears the
/// profile kept on this device. The device is always signed out, even when the
/// server cannot be reached, so the next person cannot see the account.
Future<void> logOut(BuildContext context) async {
  if (!await showLogoutConfirmation(context) || !context.mounted) return;
  final app = context.app;
  final navigator = Navigator.of(context);
  try {
    await app.accountApi.signOut();
  } on Object {
    // Local sign-out below does not depend on the server.
  }
  app.signOut();
  navigator.pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const RolePage()),
    (route) => false,
  );
}
