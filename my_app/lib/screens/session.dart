import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import 'account/logout_confirmation_dialog.dart';
import 'business/business_shell.dart';
import 'onboarding_pages.dart';
import 'role_page.dart';
import 'worker/worker_shell.dart';

Widget homeFor(UserRole? role) =>
    role == UserRole.business ? const BusinessShell() : const WorkerShell();

/// Where a signed-in user lands: the unfinished registration step if there is
/// one, otherwise the home screen of their role. The language was chosen
/// before sign-in, so it is never asked again here.
Widget screenAfterLogin(AppState app) => switch (app.onboarding) {
  OnboardingStep.name => const NamePage(),
  OnboardingStep.photo => const PhotoPage(),
  null => homeFor(app.role),
};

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
