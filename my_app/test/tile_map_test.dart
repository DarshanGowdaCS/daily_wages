import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_app/search_map.dart';
import 'package:my_app/search_map_tiles.dart';

// 1x1 transparent PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

class _BlankTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_png);
}

Future<void> _show(WidgetTester tester, SearchMapData data) async {
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TileMapProvider(
            urlTemplate: 'https://tiles.example.com/{z}/{x}/{y}.png',
            attribution: 'Test credit',
            tileProvider: _BlankTiles(),
          ).build(context, data),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  const label = 'Searching within 5 km';

  testWidgets('draws a street map, the radius ring and server markers', (
    tester,
  ) async {
    await _show(
      tester,
      const SearchMapData(
        radiusKm: 5,
        label: label,
        centerLatitude: 12.97,
        centerLongitude: 77.59,
        markers: [(id: 1, latitude: 12.98, longitude: 77.6)],
      ),
    );

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(CircleLayer), findsOneWidget);
    final markers = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markers.markers, hasLength(1));
    expect(find.text('Test credit'), findsOneWidget);
    expect(find.bySemanticsLabel(label), findsOneWidget);
  });

  testWidgets('a larger radius zooms the map out', (tester) async {
    SearchMapData data(int km) => SearchMapData(
      radiusKm: km,
      label: label,
      centerLatitude: 12.97,
      centerLongitude: 77.59,
    );
    await _show(tester, data(5));
    final near = MapCamera.of(tester.element(find.byType(TileLayer))).zoom;
    await _show(tester, data(20));
    await tester.pump();
    final far = MapCamera.of(tester.element(find.byType(TileLayer))).zoom;
    expect(far, lessThan(near));
  });

  testWidgets('pulses only while searching', (tester) async {
    const base = SearchMapData(
      radiusKm: 5,
      label: label,
      centerLatitude: 12.97,
      centerLongitude: 77.59,
    );
    await _show(tester, base);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await _show(
      tester,
      const SearchMapData(
        radiusKm: 5,
        label: label,
        centerLatitude: 12.97,
        centerLongitude: 77.59,
        pulsing: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('falls back to the offline map without coordinates', (
    tester,
  ) async {
    await _show(tester, const SearchMapData(radiusKm: 5, label: label));

    expect(find.byType(FlutterMap), findsNothing);
    expect(find.bySemanticsLabel(label), findsOneWidget);
  });

  testWidgets('shows the device position with its accuracy circle', (
    tester,
  ) async {
    await _show(
      tester,
      const SearchMapData(
        radiusKm: 5,
        label: label,
        centerLatitude: 12.97,
        centerLongitude: 77.59,
        userLatitude: 12.9712,
        userLongitude: 77.5921,
        userAccuracyMeters: 35,
      ),
    );
    final markers = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markers.markers.single.point.latitude, 12.9712);
    final circles = tester.widget<CircleLayer>(find.byType(CircleLayer));
    expect(circles.circles, hasLength(2));
    expect(circles.circles.last.radius, 35);
  });

  testWidgets('a new centre glides there instead of jumping', (tester) async {
    SearchMapData at(double lat) => SearchMapData(
      radiusKm: 5,
      label: label,
      centerLatitude: lat,
      centerLongitude: 77.59,
    );
    await _show(tester, at(12.97));
    await _show(tester, at(13.07));
    await tester.pump(const Duration(milliseconds: 300));
    final mid = MapCamera.of(tester.element(find.byType(TileLayer)));
    expect(mid.center.latitude, greaterThan(12.97));
    expect(mid.center.latitude, lessThan(13.07));

    await tester.pump(const Duration(milliseconds: 600));
    final end = MapCamera.of(tester.element(find.byType(TileLayer)));
    expect(end.center.latitude, closeTo(13.07, 0.0001));
  });
}
