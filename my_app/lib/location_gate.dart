import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';

/// Thin wrapper over the platform location APIs so tests can replace it.
class LocationAccess {
  Future<bool> isServiceOn() => Geolocator.isLocationServiceEnabled();

  Future<LocationPermission> permission() async {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    return p;
  }

  Future<void> openLocationSettings() => Geolocator.openLocationSettings();

  Future<void> openAppSettings() => Geolocator.openAppSettings();
}

LocationAccess locationAccess = LocationAccess();

/// Returns true once device location is on and permitted; false if the user cancels.
Future<bool> ensureLocationOn(BuildContext context) async {
  while (true) {
    if (!await locationAccess.isServiceOn()) {
      if (!context.mounted) return false;
      final retry = await _askLocation(
        context,
        title: '📍 Turn on location',
        message:
            'Please switch on your phone location to find jobs and workers '
            'near you.',
        settingsLabel: 'OPEN SETTINGS',
        openSettings: locationAccess.openLocationSettings,
      );
      if (!retry) return false;
      continue;
    }

    final p = await locationAccess.permission();
    if (p == LocationPermission.whileInUse || p == LocationPermission.always) {
      return true;
    }
    if (!context.mounted) return false;
    final retry = await _askLocation(
      context,
      title: '📍 Allow location access',
      message: p == LocationPermission.deniedForever
          ? 'Location permission is blocked. Open app settings and allow '
                'Location.'
          : 'KaamNow needs location permission to show jobs and workers '
                'near you.',
      settingsLabel: p == LocationPermission.deniedForever
          ? 'APP SETTINGS'
          : null,
      openSettings: locationAccess.openAppSettings,
    );
    if (!retry) return false;
  }
}

/// Resolves true when the user asks to re-check, false when they cancel.
Future<bool> _askLocation(
  BuildContext context, {
  required String title,
  required String message,
  required Future<void> Function() openSettings,
  String? settingsLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(message),
      actionsOverflowButtonSpacing: 4,
      actions: [
        if (settingsLabel != null)
          OutlinedButton(onPressed: openSettings, child: Text(settingsLabel)),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: ctx.accent),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(settingsLabel != null ? "I'VE DONE IT" : 'ALLOW'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('CANCEL'),
        ),
      ],
    ),
  );
  return result ?? false;
}
