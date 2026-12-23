import 'package:material_ui/material_ui.dart';

/// One scroll feel for the whole app: clamped, no stretch or glow on Android;
/// the platform's native bounce on iOS and macOS.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => switch (getPlatform(
    context,
  )) {
    TargetPlatform.iOS || TargetPlatform.macOS => const BouncingScrollPhysics(),
    _ => const ClampingScrollPhysics(),
  };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
