import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// One coarse worker cell; [id] is the worker's id.
typedef MapMarker = ({int id, double latitude, double longitude});

/// What a map needs to show: the search centre, the radius and the coarse
/// worker cells the server returned. Never exact coordinates.
class SearchMapData {
  const SearchMapData({
    required this.radiusKm,
    required this.label,
    this.centerLatitude,
    this.centerLongitude,
    this.markers = const [],
    this.pulsing = false,
    this.selectedMarkerId,
    this.onMarkerTap,
    this.interactive = false,
    this.onCenterChanged,
    this.userLatitude,
    this.userLongitude,
    this.userAccuracyMeters,
  });

  final int radiusKm;

  /// Spoken by screen readers, e.g. "Searching within 5 km of Sector 12".
  final String label;

  /// Null when the area was typed by name and has no coordinates.
  final double? centerLatitude;
  final double? centerLongitude;
  final List<MapMarker> markers;

  /// True while a search is running.
  final bool pulsing;

  /// Marker drawn larger and highlighted, e.g. the worker shown in a card.
  final int? selectedMarkerId;
  final ValueChanged<int>? onMarkerTap;

  /// Lets the user pan and zoom (real maps only).
  final bool interactive;

  /// Called after the user moved the map, with the point now under the pin.
  final void Function(double latitude, double longitude)? onCenterChanged;

  /// Where the device was last found, shown as a dot with its accuracy circle.
  /// Held in memory only.
  final double? userLatitude;
  final double? userLongitude;
  final double? userAccuracyMeters;
}

/// Draws the search map. [SchematicMapProvider] is the default; set
/// [searchMapProvider] to a `TileMapProvider` for real streets.
abstract class SearchMapProvider {
  const SearchMapProvider();

  Widget build(BuildContext context, SearchMapData data);
}

SearchMapProvider searchMapProvider = const SchematicMapProvider();

/// Offline map: street-grid backdrop, the radius ring, a pulse while
/// searching and a dot per approximate worker cell. Dots can be tapped; the
/// map itself does not pan.
class SchematicMapProvider extends SearchMapProvider {
  const SchematicMapProvider();

  @override
  Widget build(BuildContext context, SearchMapData data) =>
      _SchematicMap(data: data);
}

class _SchematicMap extends StatelessWidget {
  const _SchematicMap({required this.data});

  final SearchMapData data;

  void _tapMarker(Size size, Offset at) {
    MapMarker? nearest;
    var best = 28.0;
    for (final entry in _markerPoints(size, data)) {
      final d = (entry.point - at).distance;
      if (d <= best) {
        best = d;
        nearest = entry.marker;
      }
    }
    if (nearest != null) data.onMarkerTap?.call(nearest.id);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: data.label,
      child: ExcludeSemantics(
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(child: CustomPaint(painter: _BasePainter(data))),
              if (data.onMarkerTap != null)
                LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapUp: (d) => _tapMarker(box.biggest, d.localPosition),
                  ),
                ),
              RadarPulse(pulsing: data.pulsing),
              const Center(
                child: Icon(Icons.location_on, size: 40, color: kBlue),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Expanding rings from the centre, animated only while [pulsing] and not at
/// all when the system asks for no animations.
class RadarPulse extends StatefulWidget {
  const RadarPulse({super.key, required this.pulsing});

  final bool pulsing;

  @override
  State<RadarPulse> createState() => _RadarPulseState();
}

class _RadarPulseState extends State<RadarPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(RadarPulse old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final animate = widget.pulsing && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!animate && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.pulsing) return const SizedBox.shrink();
    return RepaintBoundary(child: CustomPaint(painter: _PulsePainter(_pulse)));
  }
}

/// Share of the shorter side the radius ring spans; map providers frame
/// their camera to match.
const kRingFraction = 0.34;

double _ringRadius(Size size) =>
    math.min(size.width, size.height) * kRingFraction;

/// Where each marker sits on the offline map; empty without coordinates.
List<({MapMarker marker, Offset point})> _markerPoints(
  Size size,
  SearchMapData data,
) {
  final lat = data.centerLatitude;
  final lng = data.centerLongitude;
  if (lat == null || lng == null) return const [];
  final center = size.center(Offset.zero);
  final radius = _ringRadius(size);
  final kmPerDegreeLng = 111.32 * math.cos(lat * math.pi / 180);
  return [
    for (final m in data.markers)
      () {
        final dx =
            (m.longitude - lng) * kmPerDegreeLng / data.radiusKm * radius;
        final dy = -(m.latitude - lat) * 111.32 / data.radiusKm * radius;
        var offset = Offset(dx, dy);
        if (offset.distance > radius) {
          offset = offset / offset.distance * radius;
        }
        return (marker: m, point: center + offset);
      }(),
  ];
}

class _BasePainter extends CustomPainter {
  _BasePainter(this.data);

  final SearchMapData data;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF7F8FA),
    );
    final grid = Paint()
      ..color = kBorder
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 56) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = 0.0; y < size.height; y += 56) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final center = size.center(Offset.zero);
    final radius = _ringRadius(size);
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = kBlue.withValues(alpha: 0.06),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = kBlue.withValues(alpha: 0.55),
    );

    final text = TextPainter(
      text: TextSpan(
        text: '${data.radiusKm} km',
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: kBlue,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final label = Offset(center.dx - text.width / 2, center.dy + radius + 4);
    text.paint(canvas, label);

    for (final entry in _markerPoints(size, data)) {
      final selected = entry.marker.id == data.selectedMarkerId;
      if (selected) {
        canvas.drawCircle(
          entry.point,
          15,
          Paint()..color = kBlue.withValues(alpha: 0.25),
        );
      }
      canvas.drawCircle(
        entry.point,
        selected ? 11 : 9,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        entry.point,
        selected ? 8.5 : 6.5,
        Paint()..color = selected ? kBlue : kGreenDark,
      );
    }
  }

  @override
  bool shouldRepaint(_BasePainter old) =>
      old.data.radiusKm != data.radiusKm ||
      old.data.centerLatitude != data.centerLatitude ||
      old.data.centerLongitude != data.centerLongitude ||
      old.data.markers != data.markers ||
      old.data.selectedMarkerId != data.selectedMarkerId;
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = _ringRadius(size);
    for (final offset in const [0.0, 0.5]) {
      final t = (animation.value + offset) % 1;
      final eased = Curves.easeOut.transform(t);
      canvas.drawCircle(
        center,
        radius * eased,
        Paint()..color = kBlue.withValues(alpha: 0.22 * (1 - t)),
      );
    }
  }

  @override
  bool shouldRepaint(_PulsePainter old) => false;
}
