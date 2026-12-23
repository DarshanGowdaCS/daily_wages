import 'package:material_ui/material_ui.dart';

import 'app_scroll_behavior.dart';
import 'app_state.dart';
import 'http_backend.dart';
import 'screens/role_page.dart';
import 'screens/session.dart';
import 'search_map.dart';
import 'search_map_tiles.dart';
import 'session_store.dart';
import 'theme.dart';

/// Set with `--dart-define=API_BASE_URL=https://api.example.com`; empty keeps
/// the demo data.
const _backendUrl = String.fromEnvironment('API_BASE_URL');

/// Development only: a fixed token for the reference backend in /server, e.g.
/// `--dart-define=API_TOKEN=worker:1`. Real logins will replace it.
const _devToken = String.fromEnvironment('API_TOKEN');

/// `--dart-define=MAP_TILE_URL=https://tiles.example.com/{z}/{x}/{y}.png`
/// switches the search map to real streets; empty keeps the offline map.
const _tileUrl = String.fromEnvironment('MAP_TILE_URL');
const _tileCredit = String.fromEnvironment(
  'MAP_TILE_CREDIT',
  defaultValue: '© OpenStreetMap contributors',
);

AppState _backedState() {
  // No login talks to the backend yet, so only the dev token can be sent.
  final client = BackendClient(
    baseUrl: _backendUrl,
    bearerToken: () async => _devToken.isEmpty ? null : _devToken,
  );
  return AppState(
    store: PrefsSessionStore(),
    workerDirectory: HttpWorkerDirectory(client),
    contactAccess: HttpContactAccessService(client),
    requestApi: HttpRequestApi(client),
    subscriptionApi: HttpSubscriptionApi(client),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_tileUrl.isNotEmpty) {
    searchMapProvider = const TileMapProvider(
      urlTemplate: _tileUrl,
      attribution: _tileCredit,
    );
  }
  final state = _backendUrl.isEmpty
      ? AppState(store: PrefsSessionStore())
      : _backedState();
  await state.restore();
  runApp(KaamNowApp(state: state));
}

class KaamNowApp extends StatefulWidget {
  const KaamNowApp({super.key, this.state});

  /// Lets tests supply an [AppState] with a fake clock.
  final AppState? state;

  @override
  State<KaamNowApp> createState() => _KaamNowAppState();
}

class _KaamNowAppState extends State<KaamNowApp> {
  late final _state = widget.state ?? AppState();

  // A saved login skips the role and OTP screens.
  late final Widget _home = _state.isSignedIn
      ? screenAfterLogin(_state)
      : const RolePage();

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
        scrollBehavior: const AppScrollBehavior(),
        // Keep the phone-style layout readable on wide screens.
        builder: (context, child) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: child,
          ),
        ),
        home: _home,
      ),
    );
  }
}
