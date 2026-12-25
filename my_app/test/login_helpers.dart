import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/screens/language_page.dart';
import 'package:my_app/screens/onboarding_pages.dart';

/// Taps the big primary button (Continue) on the current onboarding screen.
Future<void> tapContinue(WidgetTester tester) async {
  await tester.tap(find.byType(FilledButton).last);
  await tester.pumpAndSettle();
}

/// Types a number on the phone screen and presses Continue.
Future<void> submitPhone(
  WidgetTester tester, [
  String number = '9876543210',
]) async {
  await tester.enterText(find.byKey(const Key('phone_field')), number);
  await tester.pump();
  await tapContinue(tester);
}

/// Types a code on the code screen. It submits by itself once complete.
Future<void> submitCode(WidgetTester tester, [String code = '4725']) async {
  await tester.enterText(find.byKey(const Key('otp_field')), code);
  await tester.pumpAndSettle();
}

/// Offline-demo sign-in through the whole new flow: language (only when the
/// app shows it), role, number, code.
///
/// [roleLabel] is the card text in the language in use. With [stopAtPhone] the
/// flow ends after pressing Continue on the number screen, which is where the
/// location gate for workers appears.
Future<void> loginFlow(
  WidgetTester tester,
  String roleLabel, {
  String language = 'English',
  bool stopAtPhone = false,
  String code = '4725',
}) async {
  if (find.byType(LanguagePage).evaluate().isNotEmpty) {
    await tester.tap(find.text(language));
    await tester.pumpAndSettle();
    await tapContinue(tester);
  }
  await tester.tap(find.text(roleLabel));
  await tester.pumpAndSettle();
  await submitPhone(tester);
  if (stopAtPhone) return;
  await submitCode(tester, code);
  // The offline demo (4-digit code) now also registers a name; the photo
  // step is skipped. Server mode (longer codes) is left on its next screen.
  if (code.length == 4 && find.byType(NamePage).evaluate().isNotEmpty) {
    await tester.enterText(find.byKey(const Key('name_field')), 'Ramesh Kumar');
    await tester.pump();
    await tapContinue(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(PhotoPage),
        matching: find.byType(TextButton),
      ),
    );
    await tester.pumpAndSettle();
  }
}
