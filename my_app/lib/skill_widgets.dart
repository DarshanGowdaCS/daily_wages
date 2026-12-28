import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'models.dart';
import 'theme.dart';

const _kAnim = Duration(milliseconds: 200);
const _kGridSpacing = 12.0;

/// Occupation photo from `assets/skills/<skill>.jpg`, decoded at display size.
/// Shows a large icon on a soft tint until the photo is bundled.
class SkillImage extends StatelessWidget {
  const SkillImage({super.key, required this.skill});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final width = constraints.maxWidth;
        final cacheWidth = width.isFinite && width > 0
            ? (width * dpr).round()
            : null;
        Widget fallback() => ColoredBox(
          color: kBlueLight,
          child: Center(
            child: Icon(
              skill.icon,
              size: math.max(24, math.min(width, constraints.maxHeight) * 0.45),
              color: kBlue,
            ),
          ),
        );
        final bundled = Image.asset(
          skill.asset,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: cacheWidth,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => fallback(),
        );
        final url = skill.imageUrl;
        if (url == null) return bundled;
        return Image.network(
          url,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: cacheWidth,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => bundled,
        );
      },
    );
  }
}

/// Image-first skill tile. Pass [onTap] to make it selectable; the check
/// badge only appears on selectable tiles.
class SkillCard extends StatelessWidget {
  const SkillCard({
    super.key,
    required this.skill,
    required this.label,
    this.selected = false,
    this.onTap,
    this.showCheck,
  });

  final Skill skill;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// Show the selection badge. Defaults to true when [onTap] is set; pass
  /// false for tiles that only open something.
  final bool? showCheck;

  /// Height reserved for the two-line label, honouring the system font size.
  static double labelHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(15) * 1.3 * 2 + kSpaceS;

  @override
  Widget build(BuildContext context) {
    final selectable = onTap != null;
    return Semantics(
      button: selectable,
      selected: selectable ? selected : null,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: _kAnim,
          curve: Curves.easeOut,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: selected ? kBlueLight : Colors.white,
            borderRadius: BorderRadius.circular(kRadiusM),
            border: Border.all(
              color: selected ? context.accent : kBorder,
              width: selected ? 3 : 1.5,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        SkillImage(skill: skill),
                        if (showCheck ?? selectable)
                          Positioned(
                            top: kSpaceS,
                            right: kSpaceS,
                            child: _CheckBadge(selected: selected),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: labelHeight(context),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.3,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: selected ? context.accent : kText,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckBadge extends StatelessWidget {
  const _CheckBadge({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _kAnim,
      curve: Curves.easeOut,
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: selected ? context.accent : Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: selected ? Colors.white : kMuted, width: 2),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)],
      ),
      child: AnimatedScale(
        duration: _kAnim,
        curve: Curves.easeOutBack,
        scale: selected ? 1 : 0,
        child: const Icon(Icons.check, size: 18, color: Colors.white),
      ),
    );
  }
}

/// Lazy grid of [SkillCard]s for a [CustomScrollView]: 2 to 4 columns
/// depending on width and font scale, so labels stay readable. Only tiles
/// near the viewport are built, so their photos decode on demand.
class SliverSkillGrid extends StatelessWidget {
  const SliverSkillGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.columns,
  });

  final int itemCount;
  final NullableIndexedWidgetBuilder itemBuilder;

  /// Fixed column count; by default it adapts to the width.
  final int? columns;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(15) > 20;
    final labelHeight = SkillCard.labelHeight(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        final columns =
            this.columns ??
            (largeText
                ? 2
                : width >= 520
                ? 4
                : width >= 300
                ? 3
                : 2);
        final tile = (width - _kGridSpacing * (columns - 1)) / columns;
        // The first warm-up frame can be zero wide, which the grid rejects.
        if (tile <= 0) return const SliverToBoxAdapter();
        return SliverGrid.builder(
          itemCount: itemCount,
          itemBuilder: itemBuilder,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: _kGridSpacing,
            crossAxisSpacing: _kGridSpacing,
            childAspectRatio: tile / (tile * 0.9 + labelHeight),
          ),
        );
      },
    );
  }
}

/// Circular "+" button with a subtle press animation.
class AddSkillButton extends StatefulWidget {
  const AddSkillButton({super.key, required this.label, required this.onTap});

  /// Spoken by screen readers and shown as the long-press tooltip.
  final String label;
  final VoidCallback onTap;

  @override
  State<AddSkillButton> createState() => _AddSkillButtonState();
}

class _AddSkillButtonState extends State<AddSkillButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: widget.label,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 120),
            scale: _pressed ? 0.92 : 1,
            child: Material(
              color: context.accent,
              elevation: _pressed ? 1 : 3,
              shadowColor: const Color(0x66000000),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: widget.onTap,
                onHighlightChanged: (v) => setState(() => _pressed = v),
                child: const SizedBox(
                  width: 56,
                  height: 56,
                  child: Icon(Icons.add, size: 32, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
