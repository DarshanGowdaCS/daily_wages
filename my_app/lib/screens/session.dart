import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'role_page.dart';

Future<void> logOut(BuildContext context) async {
  final ok = await confirm(
    context,
    title: 'Log out?',
    yes: 'LOG OUT',
    color: kRed,
  );
  if (!ok || !context.mounted) return;
  context.app.signOut();
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const RolePage()),
    (route) => false,
  );
}
