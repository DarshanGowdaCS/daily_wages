import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../request_flow.dart';
import '../../widgets.dart';
import 'business_home_page.dart';
import 'business_profile_page.dart';
import 'subscription_page.dart';
import 'worker_detail_screen.dart';

class BusinessShell extends StatefulWidget {
  const BusinessShell({super.key});

  @override
  State<BusinessShell> createState() => _BusinessShellState();
}

class _BusinessShellState extends State<BusinessShell>
    with WidgetsBindingObserver {
  int _index = 0;
  StreamSubscription<RequestUpdate>? _updates;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updates = AppScope.read(context).requests.updates.listen(_notify);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updates?.cancel();
    super.dispose();
  }

  // An answer may have arrived while the app was away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final app = AppScope.read(context);
      app.requests.refreshAll();
      // Keep the last known plan if the server cannot be reached.
      app.refreshSubscription().ignore();
    }
  }

  void _notify(RequestUpdate update) {
    if (!mounted) return;
    final key = switch (update.phase) {
      RequestPhase.accepted => 'note_accepted',
      RequestPhase.declined => 'note_declined',
      RequestPhase.expired => 'note_expired',
      _ => 'note_unconfirmed',
    };
    final message = context.tr(key).replaceAll('{name}', update.worker.name);
    final navigator = Navigator.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          content: Text(
            message,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          action: SnackBarAction(
            label: context.tr('view'),
            onPressed: () => navigator.push(
              MaterialPageRoute<void>(
                builder: (_) => WorkerDetailScreen(
                  worker: update.worker,
                  wanted: [update.skill],
                ),
              ),
            ),
          ),
        ),
      );
  }

  void _go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          const BusinessHomePage(),
          const SubscriptionPage(),
          BusinessProfilePage(onSwitchTab: _go),
        ],
      ),
      bottomNavigationBar: EmojiNavBar(
        index: _index,
        onTap: _go,
        items: [
          NavItem(Icons.search, context.tr('find_workers')),
          NavItem(Icons.workspace_premium, context.tr('subscription')),
          NavItem(Icons.business, context.tr('profile')),
        ],
      ),
    );
  }
}
