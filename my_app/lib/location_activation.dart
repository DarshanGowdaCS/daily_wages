import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'location_gate.dart';
import 'theme.dart';

/// What the user did in the location sheet.
class ActivationResult {
  const ActivationResult.found(LocationOutcome this.outcome);
  const ActivationResult.manual() : outcome = null;

  /// The reading, or null when the user chose to pick the place by hand.
  final LocationOutcome? outcome;

  bool get manual => outcome == null;
}

/// Bottom sheet that gets location working: the system dialog to turn it on,
/// the permission prompt, or app settings when it is blocked. Pops a result
/// once a location is read or the user chooses manually; null when dismissed.
Future<ActivationResult?> showLocationSheet(
  BuildContext context, {
  required LocationIssue issue,
}) {
  return showModalBottomSheet<ActivationResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusL)),
    ),
    builder: (_) => _LocationSheet(issue: issue),
  );
}

class _LocationSheet extends StatefulWidget {
  const _LocationSheet({required this.issue});

  final LocationIssue issue;

  @override
  State<_LocationSheet> createState() => _LocationSheetState();
}

class _LocationSheetState extends State<_LocationSheet>
    with WidgetsBindingObserver {
  late LocationIssue _issue = widget.issue;
  bool _busy = false;
  bool _declined = false;
  bool _awaitingSettings = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from Settings re-checks once, without opening any prompt.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingSettings) {
      _awaitingSettings = false;
      _locate();
    }
  }

  Future<void> _primary() async {
    if (_busy) return;
    switch (_issue) {
      case LocationIssue.serviceOff:
        await _turnOn();
      case LocationIssue.deniedForever:
        _awaitingSettings = true;
        await locationAccess.openAppSettings();
      case LocationIssue.denied ||
          LocationIssue.timeout ||
          LocationIssue.unavailable:
        await _locate();
    }
  }

  Future<void> _turnOn() async {
    setState(() {
      _busy = true;
      _declined = false;
    });
    final answer = await locationAccess.requestEnableService();
    if (!mounted) return;
    if (answer == EnableResult.enabled) {
      await _locate(afterEnable: true);
      return;
    }
    // Declining a "better accuracy" prompt leaves location on.
    if (await locationAccess.isServiceOn()) {
      if (mounted) await _locate();
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _declined = answer == EnableResult.declined;
    });
    if (answer == EnableResult.unsupported) {
      _awaitingSettings = true;
      await locationAccess.openLocationSettings();
    }
  }

  Future<void> _locate({bool afterEnable = false}) async {
    setState(() => _busy = true);
    var outcome = await detectLocation();
    // The service flag can lag a moment behind the system dialog.
    for (var i = 0; afterEnable && i < 3; i++) {
      if (!mounted || outcome.issue != LocationIssue.serviceOff) break;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      outcome = await detectLocation();
    }
    if (!mounted) return;
    final issue = outcome.issue;
    if (issue == null) {
      Navigator.pop(context, ActivationResult.found(outcome));
      return;
    }
    setState(() {
      _busy = false;
      _declined = false;
      _issue = issue;
    });
  }

  @override
  Widget build(BuildContext context) {
    final (icon, title, body, action) = switch (_issue) {
      LocationIssue.serviceOff => (
        Icons.location_off_outlined,
        'loc_turn_on',
        _declined ? 'loc_off' : 'loc_turn_on_desc',
        'loc_turn_on',
      ),
      LocationIssue.denied => (
        Icons.my_location,
        'loc_allow_title',
        'loc_denied',
        'loc_allow',
      ),
      LocationIssue.deniedForever => (
        Icons.location_disabled,
        'loc_allow_title',
        'loc_denied_forever',
        'loc_open_app_settings',
      ),
      LocationIssue.timeout || LocationIssue.unavailable => (
        Icons.location_searching,
        'loc_failed_title',
        'loc_failed',
        'loc_try_again',
      ),
    };
    final accent = context.accent;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kSpaceL, 0, kSpaceL, kSpaceL),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Column(
                    key: ValueKey((_issue, _declined)),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon, size: 36, color: accent),
                      ),
                      const SizedBox(height: kSpaceM),
                      Text(
                        context.tr(title),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: kText,
                        ),
                      ),
                      const SizedBox(height: kSpaceS),
                      Text(
                        context.tr(body),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.35,
                          color: kMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: kSpaceL),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  minimumSize: const Size.fromHeight(56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(kRadiusM),
                  ),
                ),
                onPressed: _busy ? null : _primary,
                child: _busy
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: kSpaceM),
                          Flexible(
                            child: Text(
                              context.tr('loc_getting'),
                              style: const TextStyle(fontSize: 17),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        context.tr(action),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
              const SizedBox(height: kSpaceS),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () =>
                    Navigator.pop(context, const ActivationResult.manual()),
                child: Text(
                  context.tr('loc_manual'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
