import 'dart:io';

import 'package:flutter/foundation.dart';

/// Debug builds only: a corporate proxy (e.g. Zscaler) re-signs HTTPS with a
/// root the emulator does not trust. Accepts that only for the map tile host.
void allowTileHostBehindProxy(String tileUrlTemplate) {
  if (!kDebugMode) return;
  final host = Uri.tryParse(
    tileUrlTemplate.replaceAll(RegExp(r'\{[^}]*\}'), '0'),
  )?.host;
  if (host == null || host.isEmpty) return;
  HttpOverrides.global = _TileHostOverrides(host);
}

class _TileHostOverrides extends HttpOverrides {
  _TileHostOverrides(this.host);

  final String host;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, requestHost, port) =>
          requestHost == host;
  }
}
