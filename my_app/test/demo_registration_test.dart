import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/account_api.dart';
import 'package:my_app/app_state.dart';
import 'package:my_app/main.dart';
import 'package:my_app/photo_picker.dart';
import 'package:my_app/profile_widgets.dart';
import 'package:my_app/session_store.dart';

import 'login_helpers.dart';

/// A valid 1x1 PNG so the picture can be decoded and drawn.
final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xFF, 0xFF, 0x3F,
  0x00, 0x05, 0xFE, 0x02, 0xFE, 0xA7, 0x35, 0x81, 0x84, 0x00, 0x00, 0x00,
  0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _Picker extends PhotoPicker {
  @override
  Future<PickedPhoto?> pick(PhotoSource source) async =>
      PickedPhoto(_png, 'image/png');
}

void main() {
  test('the demo profile API keeps a picture as a data URL', () async {
    const api = DemoProfileApi();
    final url = await api.uploadProfilePhoto(_png, mimeType: 'image/png');
    expect(url, startsWith('data:image/png;base64,'));
    expect(UriData.parse(url).contentAsBytes(), _png);
  });

  test('a data-URL picture is not written to the saved session', () async {
    final store = MemorySessionStore();
    final app = AppState(store: store);
    app.signIn('+91 9876543210');
    app.avatarUrl = 'data:image/png;base64,AAAA';
    app.setBusinessName('Sri');
    final saved = await store.load();
    expect(saved.toString(), isNot(contains('data:image')));
  });

  testWidgets('demo login registers a name and a photo before Home', (
    tester,
  ) async {
    photoPicker = _Picker();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const KaamNowApp());

    await loginFlow(tester, 'I Want to Work', stopAtPhone: true);
    await submitCode(tester);
    expect(find.text("What's Your Name?"), findsOneWidget);

    await tester.enterText(find.byKey(const Key('name_field')), 'Ravi Kumar');
    await tester.pump();
    await tapContinue(tester);
    expect(find.text('Add Your Photo'), findsOneWidget);

    await tester.tap(find.text('Take Photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileAvatar), findsWidgets);

    await tapContinue(tester);
    expect(find.text('Available for Work'), findsOneWidget);
    expect(find.text("What's Your Name?"), findsNothing);
  });
}
