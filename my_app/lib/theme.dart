import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

// LinkedIn-style palette: one brand blue, light warm-grey canvas, white cards.
const kBlue = Color(0xFF0A66C2);
const kBlueLight = Color(0xFFEAF4FE);
const kGreenDark = Color(0xFF057642);
const kOrange = Color(0xFF915907);
const kRed = Color(0xFFCC1016);
const kBg = Color(0xFFF4F2EE);
const kText = Color(0xFF191919);
const kMuted = Color(0xFF666666);
const kGrey = Color(0xFFB0B0B0);
const kBorder = Color(0xFFE0DFDC);

// 8-point spacing scale and shared corner radii.
const kSpaceS = 8.0;
const kSpaceM = 16.0;
const kSpaceL = 24.0;
const kSpaceXL = 32.0;
const kRadiusM = 16.0;
const kRadiusL = 24.0;

const kLightOverlay = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
);

ThemeData buildTheme() {
  const inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(4)),
    borderSide: BorderSide(color: Color(0xFF8C8C8C)),
  );
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: kBlue,
      primary: kBlue,
      surface: Colors.white,
    ),
    scaffoldBackgroundColor: kBg,
    dividerColor: kBorder,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: kText,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: kLightOverlay,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
        borderSide: BorderSide(color: kBlue, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        side: const BorderSide(color: kBlue),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xFF283E4A),
      contentTextStyle: TextStyle(color: Colors.white),
    ),
  );
}
