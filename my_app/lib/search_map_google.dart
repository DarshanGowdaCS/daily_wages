import 'dart:math' as math;

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import 'search_map.dart';
import 'theme.dart';

/// Google Maps street map. The Android API key is set at build time (see
/// `android/app/build.gradle.kts`). Falls back to the schematic map when the
/// search area has no coordinates.
class GoogleMapProvider extends SearchMapProvider {
  const GoogleMapProvider();

  @override
  Widget build(BuildContext context, SearchMapData data) {
    if (data.centerLatitude == null || data.centerLongitude == null) {
      return const SchematicMapProvider().build(context, data);
    }
    return _GoogleSearchMap(data: data);
  }
}

class _GoogleSearchMap extends StatefulWidget {
  const _GoogleSearchMap({required this.data});

  final SearchMapData data;

  @override
  State<_GoogleSearchMap> createState() => _GoogleSearchMapState();
}

class _GoogleSearchMapState extends State<_GoogleSearchMap> {
  GoogleMapController? _controller;
  Size _size = Size.zero;
  bool _byUser = false;
  LatLng _camera = const LatLng(0, 0);

  SearchMapData get data => widget.data;
  LatLng get center => LatLng(data.centerLatitude!, data.centerLongitude!);

  // Zoom at which the radius spans [kRingFraction] of the shorter side.
  double _zoomFor(Size size) {
    final metersPerPixel =
        data.radiusKm *
        1000.0 /
        (kRingFraction * math.min(size.width, size.height));
    final cosLat = math.cos(center.latitude * math.pi / 180);
    final zoom = math.log(156543.03392 * cosLat / metersPerPixel) / math.ln2;
    return zoom.clamp(3.0, 18.0);
  }

  @override
  void didUpdateWidget(_GoogleSearchMap old) {
    super.didUpdateWidget(old);
    final moved =
        (old.data.centerLatitude! - center.latitude).abs() > 0.01 ||
        (old.data.centerLongitude! - center.longitude).abs() > 0.01;
    if (_size == Size.zero) return;
    if (old.data.radiusKm != data.radiusKm || moved) {
      _controller?.animateCamera(
        CameraUpdate.newLatLngZoom(center, _zoomFor(_size)),
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Set<Marker> _markers() => {
    for (final m in data.markers)
      Marker(
        markerId: MarkerId('${m.id}'),
        position: LatLng(m.latitude, m.longitude),
        icon: BitmapDescriptor.defaultMarkerWithHue(
          m.id == data.selectedMarkerId
              ? BitmapDescriptor.hueAzure
              : BitmapDescriptor.hueGreen,
        ),
        onTap: data.onMarkerTap == null ? null : () => data.onMarkerTap!(m.id),
      ),
  };

  Set<Circle> _circles() {
    final userLat = data.userLatitude;
    final userLng = data.userLongitude;
    final accuracy = data.userAccuracyMeters ?? 0;
    return {
      Circle(
        circleId: const CircleId('radius'),
        center: center,
        radius: data.radiusKm * 1000.0,
        fillColor: kBlue.withValues(alpha: 0.08),
        strokeColor: kBlue.withValues(alpha: 0.6),
        strokeWidth: 2,
      ),
      if (userLat != null && userLng != null) ...[
        if (accuracy > 0)
          Circle(
            circleId: const CircleId('accuracy'),
            center: LatLng(userLat, userLng),
            radius: accuracy,
            fillColor: kBlue.withValues(alpha: 0.12),
            strokeColor: kBlue.withValues(alpha: 0.3),
            strokeWidth: 1,
          ),
        Circle(
          circleId: const CircleId('you'),
          center: LatLng(userLat, userLng),
          radius: 12,
          fillColor: kBlue,
          strokeColor: Colors.white,
          strokeWidth: 3,
        ),
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: data.label,
      child: ExcludeSemantics(
        child: ClipRect(
          child: LayoutBuilder(
            builder: (context, box) {
              final size = _size = box.biggest;
              final interactive = data.interactive;
              return Stack(
                fit: StackFit.expand,
                children: [
                  GoogleMap(
                    initialCameraPosition: CameraPosition(
                      target: center,
                      zoom: _zoomFor(size),
                    ),
                    onMapCreated: (c) => _controller = c,
                    onCameraMoveStarted: () {
                      // Programmatic moves also start here; only gestures count.
                      _byUser = interactive;
                    },
                    onCameraMove: (p) => _camera = p.target,
                    onCameraIdle: () {
                      final report = data.onCenterChanged;
                      if (_byUser && report != null) {
                        report(_camera.latitude, _camera.longitude);
                      }
                      _byUser = false;
                    },
                    markers: _markers(),
                    circles: _circles(),
                    minMaxZoomPreference: const MinMaxZoomPreference(3, 18),
                    scrollGesturesEnabled: interactive,
                    zoomGesturesEnabled: interactive,
                    rotateGesturesEnabled: false,
                    tiltGesturesEnabled: false,
                    zoomControlsEnabled: false,
                    myLocationButtonEnabled: false,
                    mapToolbarEnabled: false,
                    compassEnabled: false,
                  ),
                  IgnorePointer(child: RadarPulse(pulsing: data.pulsing)),
                  const IgnorePointer(
                    child: Center(
                      child: Icon(Icons.location_on, size: 40, color: kBlue),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
