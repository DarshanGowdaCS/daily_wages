import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'search_map.dart';
import 'theme.dart';

/// Street map from any XYZ tile server. Falls back to the schematic map when
/// the search area has no coordinates. Pans and zooms only when
/// [SearchMapData.interactive] is set; the results sheet sits over the map, so
/// the two never share a touch.
///
/// Public tile servers (such as tile.openstreetmap.org) restrict heavy use;
/// production traffic needs a paid or self-hosted tile service.
class TileMapProvider extends SearchMapProvider {
  const TileMapProvider({
    required this.urlTemplate,
    required this.attribution,
    this.userAgentPackageName = 'com.kaamnow.app',
    this.tileProvider,
  });

  /// e.g. `https://tile.example.com/{z}/{x}/{y}.png`.
  final String urlTemplate;

  /// Credit the tile service requires, shown on the map.
  final String attribution;
  final String userAgentPackageName;

  /// Replaces the network tile loading, e.g. for offline tests.
  final TileProvider? tileProvider;

  @override
  Widget build(BuildContext context, SearchMapData data) {
    final lat = data.centerLatitude;
    final lng = data.centerLongitude;
    if (lat == null || lng == null) {
      return const SchematicMapProvider().build(context, data);
    }
    return _TileMap(provider: this, data: data, center: LatLng(lat, lng));
  }
}

class _TileMap extends StatefulWidget {
  const _TileMap({
    required this.provider,
    required this.data,
    required this.center,
  });

  final TileMapProvider provider;
  final SearchMapData data;
  final LatLng center;

  @override
  State<_TileMap> createState() => _TileMapState();
}

class _TileMapState extends State<_TileMap>
    with SingleTickerProviderStateMixin {
  final _controller = MapController();
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  Timer? _settled;
  Size _size = Size.zero;

  SearchMapData get data => widget.data;
  LatLng get center => widget.center;

  @override
  void didUpdateWidget(_TileMap old) {
    super.didUpdateWidget(old);
    final moved =
        (old.center.latitude - center.latitude).abs() > 0.01 ||
        (old.center.longitude - center.longitude).abs() > 0.01;
    if (old.data.radiusKm != data.radiusKm) {
      if (_size != Size.zero) _controller.move(center, _zoomFor(_size));
    } else if (moved) {
      // A pan reports its own centre back, which is within the tolerance and
      // so does not move the camera a second time.
      _glideTo(center);
    }
  }

  // One short glide; no animation when the system asks for none.
  void _glideTo(LatLng target) {
    final from = _controller.camera.center;
    final zoom = _controller.camera.zoom;
    _glide.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.move(target, zoom);
      return;
    }
    final curve = CurvedAnimation(parent: _glide, curve: Curves.easeInOut);
    void step() => _controller.move(
      LatLng(
        from.latitude + (target.latitude - from.latitude) * curve.value,
        from.longitude + (target.longitude - from.longitude) * curve.value,
      ),
      zoom,
    );
    _glide
      ..removeListener(_step)
      ..addListener(step);
    _step = step;
    _glide.forward(from: 0);
  }

  VoidCallback _step = () {};

  @override
  void dispose() {
    _glide.dispose();
    _settled?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _positionChanged(MapCamera camera, bool byUser) {
    final report = data.onCenterChanged;
    if (!byUser || report == null) return;
    _settled?.cancel();
    _settled = Timer(const Duration(milliseconds: 350), () {
      report(camera.center.latitude, camera.center.longitude);
    });
  }

  // Zoom at which the radius spans [kRingFraction] of the shorter side.
  double _zoomFor(Size size) {
    final radiusMeters = data.radiusKm * 1000.0;
    final metersPerPixel =
        radiusMeters / (kRingFraction * math.min(size.width, size.height));
    final cosLat = math.cos(center.latitude * math.pi / 180);
    final zoom = math.log(156543.03392 * cosLat / metersPerPixel) / math.ln2;
    return zoom.clamp(3.0, 18.0);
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
              final userLat = data.userLatitude;
              final userLng = data.userLongitude;
              final user = userLat == null || userLng == null
                  ? null
                  : LatLng(userLat, userLng);
              return Stack(
                fit: StackFit.expand,
                children: [
                  FlutterMap(
                    mapController: _controller,
                    options: MapOptions(
                      initialCenter: center,
                      initialZoom: _zoomFor(size),
                      minZoom: 3,
                      maxZoom: 18,
                      onPositionChanged: (camera, byUser) =>
                          _positionChanged(camera, byUser),
                      interactionOptions: InteractionOptions(
                        flags: data.interactive
                            ? InteractiveFlag.drag |
                                  InteractiveFlag.pinchZoom |
                                  InteractiveFlag.doubleTapZoom |
                                  InteractiveFlag.flingAnimation
                            : InteractiveFlag.none,
                      ),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: widget.provider.urlTemplate,
                        userAgentPackageName:
                            widget.provider.userAgentPackageName,
                        tileProvider: widget.provider.tileProvider,
                      ),
                      CircleLayer(
                        circles: [
                          CircleMarker(
                            point: center,
                            radius: data.radiusKm * 1000.0,
                            useRadiusInMeter: true,
                            color: kBlue.withValues(alpha: 0.08),
                            borderColor: kBlue.withValues(alpha: 0.6),
                            borderStrokeWidth: 1.5,
                          ),
                          if (user != null &&
                              (data.userAccuracyMeters ?? 0) > 0)
                            CircleMarker(
                              point: user,
                              radius: data.userAccuracyMeters!,
                              useRadiusInMeter: true,
                              color: kBlue.withValues(alpha: 0.12),
                              borderColor: kBlue.withValues(alpha: 0.3),
                              borderStrokeWidth: 1,
                            ),
                        ],
                      ),
                      MarkerLayer(
                        markers: [
                          if (user != null)
                            Marker(
                              point: user,
                              width: 28,
                              height: 28,
                              child: const _YouDot(),
                            ),
                          for (final m in data.markers)
                            Marker(
                              point: LatLng(m.latitude, m.longitude),
                              width: 44,
                              height: 44,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: data.onMarkerTap == null
                                    ? null
                                    : () => data.onMarkerTap!(m.id),
                                child: Center(
                                  child: _Dot(
                                    selected: m.id == data.selectedMarkerId,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  RadarPulse(pulsing: data.pulsing),
                  const Center(
                    child: Icon(Icons.location_on, size: 40, color: kBlue),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    child: ColoredBox(
                      color: const Color(0xCCFFFFFF),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          widget.provider.attribution,
                          style: const TextStyle(fontSize: 10, color: kText),
                        ),
                      ),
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

class _YouDot extends StatelessWidget {
  const _YouDot();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        color: kBlue,
        shape: BoxShape.circle,
        border: Border.fromBorderSide(
          BorderSide(color: Colors.white, width: 3),
        ),
        boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 6)],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final size = selected ? 26.0 : 18.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: selected ? kBlue : kGreenDark,
        shape: BoxShape.circle,
        border: const Border.fromBorderSide(
          BorderSide(color: Colors.white, width: 2.5),
        ),
        boxShadow: selected
            ? [BoxShadow(color: kBlue.withValues(alpha: 0.35), blurRadius: 8)]
            : null,
      ),
    );
  }
}
