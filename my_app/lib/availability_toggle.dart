import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'theme.dart';

const _kAnim = Duration(milliseconds: 250);
const _kOnTint = Color(0xFFE8F5EE);
const _kOffTrack = Color(0xFF8A8F94);

/// Large availability switch. State is shown by colour, icon and text, so it
/// never depends on colour alone.
class AvailabilityToggle extends StatelessWidget {
  const AvailabilityToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.busy = false,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  /// While true the change is pending: a spinner shows and taps are ignored.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final title = context.tr('available_for_work');
    final status = context.tr(value ? 'available' : 'not_available');
    final color = value ? kGreenDark : kMuted;
    return Semantics(
      container: true,
      toggled: value,
      enabled: !busy,
      label: title,
      value: status,
      onTap: busy ? null : () => onChanged(!value),
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: _kAnim,
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: value ? _kOnTint : Colors.white,
            borderRadius: BorderRadius.circular(kRadiusL),
            border: Border.all(
              color: value ? kGreenDark : kBorder,
              width: value ? 2 : 1.5,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(kRadiusL),
              onTap: busy ? null : () => onChanged(!value),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 96),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: kSpaceM,
                    vertical: kSpaceM,
                  ),
                  child: Row(
                    children: [
                      AnimatedSwitcher(
                        duration: _kAnim,
                        child: Icon(
                          value ? Icons.check_circle : Icons.remove_circle,
                          key: ValueKey(value),
                          size: 36,
                          color: color,
                        ),
                      ),
                      const SizedBox(width: kSpaceM),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: kMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            AnimatedDefaultTextStyle(
                              duration: _kAnim,
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: color,
                              ),
                              child: Text(status),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: kSpaceM),
                      _SwitchTrack(on: value, busy: busy),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchTrack extends StatelessWidget {
  const _SwitchTrack({required this.on, required this.busy});

  final bool on;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final color = on ? kGreenDark : _kOffTrack;
    return AnimatedContainer(
      duration: _kAnim,
      curve: Curves.easeOut,
      width: 72,
      height: 40,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: AnimatedAlign(
        duration: _kAnim,
        curve: Curves.easeOut,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: color,
                  ),
                )
              : Icon(on ? Icons.check : Icons.close, size: 20, color: color),
        ),
      ),
    );
  }
}
