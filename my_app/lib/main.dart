import 'package:material_ui/material_ui.dart';

import 'app_scroll_behavior.dart';
import 'app_state.dart';
import 'auth_api.dart';
import 'account_api.dart';
import 'dev_tls.dart';
import 'http_backend.dart';
import 'play_billing.dart';
import 'screens/language_page.dart';
import 'screens/session.dart';
import 'search_map.dart';
import 'search_map_google.dart';
import 'search_map_tiles.dart';
import 'secure_token_store.dart';
import 'session_store.dart';
import 'theme.dart';
import 'worker_api.dart';

/// Set with `--dart-define=API_BASE_URL=https://api.example.com`; empty keeps
/// the demo data.
const _backendUrl = String.fromEnvironment('API_BASE_URL');

/// Development only: a fixed token for the reference backend in /server, e.g.
/// `--dart-define=API_TOKEN=worker:1`. Real logins will replace it.
const _devToken = String.fromEnvironment('API_TOKEN');

/// `--dart-define=GOOGLE_MAPS_API_KEY=...` shows the search on Google Maps.
/// Without it the street map below is used.
const _googleMapsKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');

/// `--dart-define=MAP_TILE_URL=https://tiles.example.com/{z}/{x}/{y}.png`
/// picks another tile server. The default is OpenStreetMap, which restricts
/// heavy use; production traffic needs Google Maps or a paid tile service.
const _tileUrl = String.fromEnvironment(
  'MAP_TILE_URL',
  defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
);
const _tileCredit = String.fromEnvironment(
  'MAP_TILE_CREDIT',
  defaultValue: '© OpenStreetMap contributors',
);

AppState _backedState() {
  // A dev token talks to the in-memory reference server; without one the user
  // signs in with a code sent to their phone and the tokens stay in secure
  // storage.
  AuthApi? authApi;
  SessionTokens? tokens;
  if (_devToken.isEmpty) {
    authApi = HttpAuthApi(
      BackendClient(baseUrl: _backendUrl, bearerToken: () async => null),
    );
    tokens = SessionTokens(store: SecureTokenStore(), auth: authApi);
  }
  final client = BackendClient(
    baseUrl: _backendUrl,
    bearerToken: tokens?.bearerToken ?? () async => _devToken,
  );
  return AppState(
    store: PrefsSessionStore(),
    authApi: authApi,
    tokens: tokens,
    workerApi: HttpWorkerApi(client),
    accountApi: tokens == null
        ? const UnavailableAccountApi()
        : HttpAccountApi(client, tokens),
    workerDirectory: HttpWorkerDirectory(client),
    contactAccess: HttpContactAccessService(client),
    requestApi: HttpRequestApi(client),
    subscriptionApi: HttpSubscriptionApi(client),
    storeBilling: deviceStoreBilling(),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_googleMapsKey.isNotEmpty) {
    searchMapProvider = const GoogleMapProvider();
  } else if (_tileUrl.isNotEmpty) {
    allowTileHostBehindProxy(_tileUrl);
    searchMapProvider = const TileMapProvider(
      urlTemplate: _tileUrl,
      attribution: _tileCredit,
    );
  }
  final state = _backendUrl.isEmpty
      ? AppState(store: PrefsSessionStore())
      : _backedState();
  await state.restore();
  runApp(ZludoApp(state: state));
}

class ZludoApp extends StatefulWidget {
  const ZludoApp({super.key, this.state});

  /// Lets tests supply an [AppState] with a fake clock.
  final AppState? state;

  @override
  State<ZludoApp> createState() => _ZludoAppState();
}

class _ZludoAppState extends State<ZludoApp> {
  late final _state = widget.state ?? AppState();

  // A saved login skips the role and OTP screens.
  // Signed in: home (or the unfinished registration step). Signed out: the
  // language picker on every launch, with the saved language preselected.
  late final Widget _home = _state.isSignedIn
      ? screenAfterLogin(_state)
      : const LanguagePage();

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
        title: 'Zludo',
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
