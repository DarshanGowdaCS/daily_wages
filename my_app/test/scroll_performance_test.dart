import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:my_app/app_scroll_behavior.dart';
import 'package:my_app/models.dart';
import 'package:my_app/skill_widgets.dart';

Widget _app(TargetPlatform platform, Widget body) => MaterialApp(
  theme: ThemeData(platform: platform),
  scrollBehavior: const AppScrollBehavior(),
  home: Scaffold(body: body),
);

void main() {
  testWidgets(
    'Android scrolls with clamping physics and no overscroll effect',
    (tester) async {
      await tester.pumpWidget(
        _app(
          TargetPlatform.android,
          ListView(children: const [SizedBox(height: 3000)]),
        ),
      );
      final state = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(state.position.physics.parent, isA<ClampingScrollPhysics>());
      expect(find.byType(StretchingOverscrollIndicator), findsNothing);
      expect(find.byType(GlowingOverscrollIndicator), findsNothing);
    },
  );

  testWidgets('iOS keeps the native bounce', (tester) async {
    await tester.pumpWidget(
      _app(
        TargetPlatform.iOS,
        ListView(children: const [SizedBox(height: 3000)]),
      ),
    );
    final state = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(state.position.physics.parent, isA<BouncingScrollPhysics>());
  });

  testWidgets('skill grid builds only the tiles near the viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        TargetPlatform.android,
        CustomScrollView(
          slivers: [
            SliverSkillGrid(
              itemCount: 400,
              itemBuilder: (_, i) => SkillCard(
                skill: Skill.workerOptions.first,
                label: 'Skill $i',
              ),
            ),
          ],
        ),
      ),
    );
    expect(find.byType(SkillCard).evaluate().length, lessThan(40));
  });
}
