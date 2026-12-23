import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'worker_directory.dart';

/// Answer of the system's "turn on location" dialog.
enum EnableResult {
  /// Location is on, now or after the user accepted.
  enabled,

  /// The user dismissed the system dialog.
  declined,

  /// No system dialog is available (no Play Services, or not Android).
  unsupported,
}

/// Thin wrapper over the platform location APIs so tests can replace it.
class LocationAccess {
  static const _settings = MethodChannel('com.tkm.ownapp/location_settings');

  Future<bool> isServiceOn() => Geolocator.isLocationServiceEnabled();

  /// Shows Android's own dialog to turn location on (Play Services location
  /// settings check). The user must approve it; nothing is switched on
  /// silently.
  Future<EnableResult> requestEnableService() async {
    try {
      final answer = await _settings.invokeMethod<String>('requestEnable');
      return switch (answer) {
        'enabled' || 'alreadyEnabled' => EnableResult.enabled,
        'declined' => EnableResult.declined,
        _ => EnableResult.unsupported,
      };
    } on MissingPluginException {
      return EnableResult.unsupported;
    } on PlatformException {
      return EnableResult.unsupported;
    }
  }

  /// The system dialog where there is one, the location settings otherwise.
  Future<void> turnOnService() async {
    if (await requestEnableService() == EnableResult.unsupported) {
      await openLocationSettings();
    }
  }

  Future<LocationPermission> permission() async {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    return p;
  }

  Future<void> openLocationSettings() => Geolocator.openLocationSettings();

  Future<void> openAppSettings() => Geolocator.openAppSettings();

  /// True when permission was already granted. Never shows a prompt.
  Future<bool> hasPermission() async {
    final p = await Geolocator.checkPermission();
    return p == LocationPermission.whileInUse || p == LocationPermission.always;
  }

  /// One fresh reading, never a cached one, and no tracking is started. GPS
  /// first; if it times out (indoors) one network-based reading is tried.
  Future<DeviceFix> currentFix() async {
    Future<Position> read(LocationAccuracy accuracy, Duration limit) =>
        Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(
            accuracy: accuracy,
            timeLimit: limit,
          ),
        );
    Position p;
    try {
      p = await read(LocationAccuracy.high, const Duration(seconds: 12));
    } on TimeoutException {
      p = await read(LocationAccuracy.low, const Duration(seconds: 6));
    }
    return (
      latitude: p.latitude,
      longitude: p.longitude,
      accuracyMeters: p.accuracy,
    );
  }

  /// Locality for display, or null when none is found in time.
  Future<String?> placeName(double latitude, double longitude) async {
    try {
      final marks = await Geocoding()
          .placemarkFromCoordinates(latitude, longitude)
          .timeout(const Duration(seconds: 4));
      for (final m in marks) {
        final parts = <String>[
          for (final part in [m.subLocality, m.locality])
            if (part != null && part.trim().isNotEmpty) part.trim(),
        ];
        if (parts.isNotEmpty) return parts.join(', ');
      }
    } on Object {
      // No geocoder or no network: the area is shown without a name.
    }
    return null;
  }
}

LocationAccess locationAccess = LocationAccess();

typedef DeviceFix = ({
  double latitude,
  double longitude,
  double accuracyMeters,
});

enum LocationIssue { serviceOff, denied, deniedForever, timeout, unavailable }

/// Readings worse than this (metres) still work but are flagged.
const kPoorAccuracyMeters = 150.0;

class LocationOutcome {
  const LocationOutcome.found(DeviceFix this.fix) : issue = null;
  const LocationOutcome.failed(LocationIssue this.issue) : fix = null;

  final DeviceFix? fix;
  final LocationIssue? issue;

  bool get poorAccuracy =>
      fix != null && !(fix!.accuracyMeters <= kPoorAccuracyMeters);

  /// Rounded to about one kilometre before it is used for a search.
  SearchArea? get area =>
      fix == null ? null : SearchArea.near(fix!.latitude, fix!.longitude);
}

bool _valid(DeviceFix f) =>
    f.latitude.isFinite &&
    f.longitude.isFinite &&
    f.latitude.abs() <= 90 &&
    f.longitude.abs() <= 180 &&
    !(f.latitude == 0 && f.longitude == 0);

/// Reads the device location once. Checks that location is on and allowed,
/// asks for foreground permission only when [askPermission] is true, and
/// reports why it could not read instead of guessing a place.
Future<LocationOutcome> detectLocation({bool askPermission = true}) async {
  try {
    if (!await locationAccess.isServiceOn()) {
      return const LocationOutcome.failed(LocationIssue.serviceOff);
    }
    if (askPermission) {
      final p = await locationAccess.permission();
      if (p == LocationPermission.deniedForever) {
        return const LocationOutcome.failed(LocationIssue.deniedForever);
      }
      if (p != LocationPermission.whileInUse &&
          p != LocationPermission.always) {
        return const LocationOutcome.failed(LocationIssue.denied);
      }
    } else if (!await locationAccess.hasPermission()) {
      return const LocationOutcome.failed(LocationIssue.denied);
    }
    final fix = await locationAccess.currentFix();
    if (!_valid(fix)) {
      return const LocationOutcome.failed(LocationIssue.unavailable);
    }
    return LocationOutcome.found(fix);
  } on TimeoutException {
    return const LocationOutcome.failed(LocationIssue.timeout);
  } on LocationServiceDisabledException {
    return const LocationOutcome.failed(LocationIssue.serviceOff);
  } on PermissionDeniedException {
    return const LocationOutcome.failed(LocationIssue.denied);
  } on Object {
    return const LocationOutcome.failed(LocationIssue.unavailable);
  }
}

/// Returns true once device location is on and permitted; false if the user cancels.
Future<bool> ensureLocationOn(BuildContext context) async {
  while (true) {
    if (!await locationAccess.isServiceOn()) {
      if (!context.mounted) return false;
      final retry = await _askLocation(
        context,
        title: '📍 Turn on location',
        message:
            'Please switch on your phone location to find workers '
            'near you.',
        settingsLabel: 'TURN ON',
        openSettings: locationAccess.turnOnService,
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
          : 'KaamNow needs location permission to show workers '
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
