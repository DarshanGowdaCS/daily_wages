import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:my_app/location_gate.dart';

class _Access extends LocationAccess {
  DeviceFix fix = (latitude: 12.9716, longitude: 77.5946, accuracyMeters: 10);
  LocationPermission permissionResult = LocationPermission.whileInUse;
  bool granted = true;
  int asked = 0;
  int reads = 0;

  @override
  Future<bool> isServiceOn() async => true;

  @override
  Future<LocationPermission> permission() async {
    asked++;
    return permissionResult;
  }

  @override
  Future<bool> hasPermission() async => granted;

  @override
  Future<DeviceFix> currentFix() async {
    reads++;
    return fix;
  }
}

void main() {
  late _Access access;

  setUp(() {
    access = _Access();
    locationAccess = access;
  });

  test('a good reading is rounded to about one kilometre', () async {
    final outcome = await detectLocation();
    expect(outcome.issue, isNull);
    expect(outcome.poorAccuracy, isFalse);
    expect(outcome.area?.latitude, 12.97);
    expect(outcome.area?.longitude, 77.59);
  });

  test('coordinates that cannot be real are rejected', () async {
    for (final bad in [
      (latitude: 0.0, longitude: 0.0, accuracyMeters: 5.0),
      (latitude: 91.0, longitude: 10.0, accuracyMeters: 5.0),
      (latitude: 10.0, longitude: 181.0, accuracyMeters: 5.0),
      (latitude: double.nan, longitude: 10.0, accuracyMeters: 5.0),
    ]) {
      access.fix = bad;
      final outcome = await detectLocation();
      expect(outcome.issue, LocationIssue.unavailable);
      expect(outcome.area, isNull);
    }
  });

  test('unknown accuracy counts as poor', () async {
    access.fix = (latitude: 12.9, longitude: 77.5, accuracyMeters: double.nan);
    expect((await detectLocation()).poorAccuracy, isTrue);
  });

  test('without asking, a missing permission never prompts or reads', () async {
    access.granted = false;
    final outcome = await detectLocation(askPermission: false);
    expect(outcome.issue, LocationIssue.denied);
    expect(access.asked, 0);
    expect(access.reads, 0);
  });

  test('a blocked permission is reported and nothing is read', () async {
    access.permissionResult = LocationPermission.deniedForever;
    final outcome = await detectLocation();
    expect(outcome.issue, LocationIssue.deniedForever);
    expect(access.reads, 0);
  });

  group('system dialog to turn location on', () {
    const channel = MethodChannel('com.tkm.ownapp/location_settings');

    Future<EnableResult> ask(Future<Object?> Function() reply) async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) => reply());
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return LocationAccess().requestEnableService();
    }

    test('accepting or already being on counts as enabled', () async {
      expect(await ask(() async => 'enabled'), EnableResult.enabled);
      expect(await ask(() async => 'alreadyEnabled'), EnableResult.enabled);
    });

    test('dismissing the dialog is reported as declined', () async {
      expect(await ask(() async => 'declined'), EnableResult.declined);
    });

    test('no dialog, an error or no platform code means unsupported', () async {
      expect(await ask(() async => 'unsupported'), EnableResult.unsupported);
      expect(
        await ask(() async => throw PlatformException(code: 'busy')),
        EnableResult.unsupported,
      );
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(
        await LocationAccess().requestEnableService(),
        EnableResult.unsupported,
      );
    });
  });
}
