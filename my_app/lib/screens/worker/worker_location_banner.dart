import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../location_gate.dart';
import '../../models.dart';
import '../../theme.dart';

/// Asks a signed-in worker to turn location on when Home opens, then sends the
/// position so businesses nearby can find them. If it is refused, a banner
/// stays on Home with a retry; the rest of the app keeps working.
class WorkerLocationBanner extends StatefulWidget {
  const WorkerLocationBanner({super.key});

  @override
  State<WorkerLocationBanner> createState() => _WorkerLocationBannerState();
}

class _WorkerLocationBannerState extends State<WorkerLocationBanner> {
  bool _missing = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  Future<void> _locate() async {
    if (_busy || !mounted) return;
    final app = context.app;
    // The offline demo has no server to tell where the worker is.
    if (app.authApi == null || app.role != UserRole.worker) return;
    setState(() => _busy = true);
    var found = false;
    try {
      if (await ensureLocationOn(context)) {
        final fix = await locationAccess.currentFix();
        await app.publishWorkerLocation(fix.latitude, fix.longitude);
        found = true;
      }
    } on Object {
      // Shown as the banner below; the worker can retry.
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _missing = !found;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_missing) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: kSpaceL),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(kSpaceM),
          decoration: BoxDecoration(
            color: kBlueLight,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              const Icon(Icons.location_off, color: kBlue),
              const SizedBox(width: kSpaceM),
              Expanded(
                child: Text(
                  context.tr('loc_banner'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: kText,
                  ),
                ),
              ),
              const SizedBox(width: kSpaceS),
              TextButton(
                onPressed: _busy ? null : _locate,
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                child: Text(context.tr('loc_banner_action')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
