import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'screens/language_page.dart';
import 'theme.dart';

void main() {
  runApp(const KaamNowApp());
}

class KaamNowApp extends StatefulWidget {
  const KaamNowApp({super.key});

  @override
  State<KaamNowApp> createState() => _KaamNowAppState();
}

class _KaamNowAppState extends State<KaamNowApp> {
  final _state = AppState();

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      notifier: _state,
      child: MaterialApp(
        title: 'KaamNow',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        // Keep the phone-style layout readable on wide screens.
        builder: (context, child) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: child,
          ),
        ),
        home: const LanguagePage(),
      ),
    );
  }
}
