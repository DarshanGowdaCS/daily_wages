import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'models.dart';
import 'theme.dart';

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

void speak(BuildContext context) =>
    showSnack(context, '🔊 Voice reading is coming soon');

PreferredSizeWidget topBar(
  BuildContext context,
  String title, {
  List<Widget> actions = const [],
}) {
  return AppBar(
    backgroundColor: Colors.white,
    foregroundColor: kText,
    systemOverlayStyle: kLightOverlay,
    shape: const Border(bottom: BorderSide(color: kBorder)),
    title: Text(
      title,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
    actions: actions,
  );
}

class VoiceAction extends StatelessWidget {
  const VoiceAction({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Read aloud',
      onPressed: () => speak(context),
      icon: const Text('🔊', style: TextStyle(fontSize: 22)),
    );
  }
}

/// Scrollable page content with an optional fixed button area at the bottom.
class ScreenBody extends StatelessWidget {
  const ScreenBody({super.key, required this.children, this.bottom});

  final List<Widget> children;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: children,
            ),
          ),
        ),
        if (bottom != null)
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: kBorder)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: bottom,
              ),
            ),
          ),
      ],
    );
  }
}

class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    this.onPressed,
    this.color,
    this.outlined = false,
    this.fontSize = 17,
    this.padding = 14,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final bool outlined;
  final double fontSize;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final base = color ?? context.accent;
    final enabled = onPressed != null;
    final fill = !enabled
        ? const Color(0xFFE9E5DF)
        : (outlined ? Colors.transparent : base);
    final fg = !enabled ? kGrey : (outlined ? base : Colors.white);
    return Material(
      color: fill,
      shape: StadiumBorder(
        side: outlined
            ? BorderSide(color: enabled ? base : kGrey, width: 1.5)
            : BorderSide.none,
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minHeight: 48),
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: padding - 4),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: fg,
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class BigTile extends StatelessWidget {
  const BigTile({
    super.key,
    required this.emoji,
    required this.label,
    this.sub,
    this.selected = false,
    this.onTap,
    this.borderColor,
    this.emojiSize = 40,
    this.labelSize = 15,
    this.verticalPadding = 14,
    this.labelColor,
  });

  final String emoji;
  final String label;
  final String? sub;
  final bool selected;
  final VoidCallback? onTap;
  final Color? borderColor;
  final double emojiSize;
  final double labelSize;
  final double verticalPadding;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final border = selected ? (borderColor ?? context.accent) : null;
    return Material(
      color: selected ? kBlueLight : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: border ?? kBorder,
          width: border != null ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 6,
            vertical: verticalPadding,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (emoji.isNotEmpty)
                Text(emoji, style: TextStyle(fontSize: emojiSize)),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: labelSize,
                  fontWeight: FontWeight.w800,
                  color: labelColor,
                ),
              ),
              if (sub != null && sub!.isNotEmpty)
                Text(
                  sub!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: kMuted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lays children in equal-width columns; each tile keeps its natural height.
class TileGrid extends StatelessWidget {
  const TileGrid({
    super.key,
    required this.columns,
    required this.children,
    this.spacing = 10,
  });

  final int columns;
  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // The first frame can briefly report zero width on Android.
        final width =
            ((constraints.maxWidth - spacing * (columns - 1)) / columns).clamp(
              0.0,
              double.infinity,
            );
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.children,
    this.color = Colors.white,
    this.borderColor,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    this.onTap,
  });

  final List<Widget> children;
  final Color color;
  final Color? borderColor;
  final CrossAxisAlignment crossAxisAlignment;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: borderColor ?? kBorder,
          width: borderColor != null ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: crossAxisAlignment,
            spacing: 6,
            children: children,
          ),
        ),
      ),
    );
  }
}

enum TagKind { green, yellow, red, blue }

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.kind = TagKind.green});

  final String text;
  final TagKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (kind) {
      TagKind.green => (const Color(0xFFE3F4EA), kGreenDark),
      TagKind.yellow => (const Color(0xFFFCEFD6), kOrange),
      TagKind.red => (const Color(0xFFFBE4E4), kRed),
      TagKind.blue => (kBlueLight, kBlue),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.accent;
    return Material(
      color: selected ? c : Colors.white,
      shape: StadiumBorder(
        side: BorderSide(color: selected ? c : const Color(0xFF8C8C8C)),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : kMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class VoiceButton extends StatelessWidget {
  const VoiceButton({super.key, this.emoji = '🔊', this.size = 70});

  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: GestureDetector(
          onTap: () => speak(context),
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: kBlue,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: kBlueLight, spreadRadius: 8)],
            ),
            child: Text(emoji, style: TextStyle(fontSize: size * 0.48)),
          ),
        ),
      ),
    );
  }
}

class StepBar extends StatelessWidget {
  const StepBar({super.key, required this.step, this.total = 4});

  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 4,
      children: [
        for (var i = 1; i <= total; i++)
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                color: i <= step ? context.accent : kBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
      ],
    );
  }
}

class MapPlaceholder extends StatelessWidget {
  const MapPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 90,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE3EFFA), Color(0xFFD0E4F7)],
        ),
      ),
      child: const Text('🗺️📍', style: TextStyle(fontSize: 36)),
    );
  }
}

class AvatarCircle extends StatelessWidget {
  const AvatarCircle({super.key, this.emoji = '👷', this.size = 48});

  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFE9E5DF),
        shape: BoxShape.circle,
      ),
      child: Text(emoji, style: TextStyle(fontSize: size * 0.55)),
    );
  }
}

class NavItem {
  const NavItem(this.icon, this.label);
  final IconData icon;
  final String label;
}

class EmojiNavBar extends StatelessWidget {
  const EmojiNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: kBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: InkWell(
                  onTap: () => onTap(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          items[i].icon,
                          size: 26,
                          color: i == index ? kText : kMuted,
                        ),
                        Text(
                          items[i].label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: i == index
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: i == index ? kText : kMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          height: 2,
                          width: 40,
                          color: i == index ? kText : Colors.transparent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    this.value,
    this.trailing,
    this.onTap,
  });

  final String label;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(label, style: const TextStyle(fontSize: 15))),
            const SizedBox(width: 8),
            if (value != null)
              Text(
                value!,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class SmallText extends StatelessWidget {
  const SmallText(this.text, {super.key, this.center = false});

  final String text;
  final bool center;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: center ? TextAlign.center : null,
      style: const TextStyle(fontSize: 12, color: kMuted),
    );
  }
}

class Wage extends StatelessWidget {
  const Wage(this.text, {super.key, this.size = 22});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w900,
        color: kGreenDark,
      ),
    );
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  String yes = 'YES',
  Color? color,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('NO'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: color ?? ctx.accent),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> askText(
  BuildContext context, {
  required String title,
  required String initial,
  TextInputType? keyboardType,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: keyboardType,
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('CANCEL'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: ctx.accent),
          onPressed: () => Navigator.pop(ctx, controller.text),
          child: const Text('SAVE'),
        ),
      ],
    ),
  );
}

void showHelpDialog(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text(
        '🆘 Help',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      content: const Text(
        '• Tap 🔊 on any screen to hear it read aloud.\n'
        '• Tap big pictures to choose. Typing is rarely needed.\n'
        '• Workers: find a job, press APPLY, and check in when you reach.\n'
        '• Businesses: post a job, hire applicants, mark attendance and pay.\n'
        '• Payment problem? Use the red REPORT button.',
        style: TextStyle(fontSize: 16, height: 1.5),
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: ctx.accent),
          onPressed: () => Navigator.pop(ctx),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

void showLanguageSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final app = ctx.app;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: TileGrid(
            columns: 2,
            children: [
              for (final l in AppLanguage.values)
                BigTile(
                  emoji: '',
                  label: l.native,
                  sub: l.latin.isEmpty ? ' ' : l.latin,
                  selected: app.language == l,
                  onTap: () {
                    app.setLanguage(l);
                    Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

void showAlertsSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => ListenableBuilder(
      listenable: ctx.app,
      builder: (ctx, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: SwitchListTile(
            value: ctx.app.alertsOn,
            onChanged: ctx.app.setAlerts,
            title: const Text(
              '🔔 Job alerts',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            subtitle: const Text('Get a notification for new work near you'),
          ),
        ),
      ),
    ),
  );
}
