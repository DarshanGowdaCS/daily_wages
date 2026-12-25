import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'login_page.dart';

/// "I want to work" or "I need workers". Used for first-time sign-up and for
/// signing back in. It never changes an account's role by itself: the server
/// rejects a number that belongs to the other role.
class RolePage extends StatelessWidget {
  const RolePage({super.key});

  void _choose(BuildContext context, UserRole role) {
    context.app.setRole(role);
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const LoginPage()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        automaticallyImplyLeading: Navigator.of(context).canPop(),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kSpaceL, 0, kSpaceL, kSpaceL),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.tr('ob_role_title'),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: kText,
                  ),
                ),
              ),
              const SizedBox(height: kSpaceL),
              Expanded(
                child: _RoleCard(
                  icon: Icons.engineering_rounded,
                  color: kBlue,
                  title: context.tr('ob_role_worker'),
                  sub: context.tr('ob_role_worker_sub'),
                  onTap: () => _choose(context, UserRole.worker),
                ),
              ),
              const SizedBox(height: kSpaceM),
              Expanded(
                child: _RoleCard(
                  icon: Icons.storefront_rounded,
                  color: kGreenDark,
                  title: context.tr('ob_role_business'),
                  sub: context.tr('ob_role_business_sub'),
                  onTap: () => _choose(context, UserRole.business),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.sub,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title. $sub',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.white,
        elevation: 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusL),
          side: const BorderSide(color: kBorder),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(kRadiusL),
          onTap: onTap,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(kSpaceM),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 48, color: color),
                  ),
                  const SizedBox(height: kSpaceM),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: kText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sub,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, color: kMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
