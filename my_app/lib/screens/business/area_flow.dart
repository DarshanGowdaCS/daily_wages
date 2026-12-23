import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../location_gate.dart';
import '../../theme.dart';
import '../../worker_directory.dart';

/// Lets the business pick where to look: by name, or once from the device.
/// Returns the chosen area, or null when dismissed.
Future<SearchArea?> showAreaSheet(BuildContext context, {String? note}) {
  return showModalBottomSheet<SearchArea>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    showDragHandle: true,
    builder: (_) => _AreaSheet(note: note),
  );
}

class _AreaSheet extends StatefulWidget {
  const _AreaSheet({this.note});

  final String? note;

  @override
  State<_AreaSheet> createState() => _AreaSheetState();
}

class _AreaSheetState extends State<_AreaSheet> {
  final _name = TextEditingController();
  String? _note;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    _note = widget.note;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _name.text.trim();
    if (text.isEmpty) return;
    Navigator.pop(context, SearchArea.named(text));
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final outcome = await detectLocation();
    if (!mounted) return;
    final area = outcome.area;
    if (area != null) {
      Navigator.pop(context, area);
      return;
    }
    setState(() {
      _locating = false;
      _note = context.tr(switch (outcome.issue) {
        LocationIssue.denied => 'loc_denied',
        LocationIssue.deniedForever => 'loc_denied_forever',
        LocationIssue.serviceOff => 'loc_off',
        _ => 'loc_failed',
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        kSpaceL,
        0,
        kSpaceL,
        kSpaceL + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr('area_sheet_title'),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: kText,
              ),
            ),
            if (_note != null) ...[
              const SizedBox(height: kSpaceS),
              Text(_note!, style: const TextStyle(fontSize: 15, color: kMuted)),
            ],
            const SizedBox(height: kSpaceM),
            TextField(
              controller: _name,
              autofocus: widget.note != null,
              textInputAction: TextInputAction.done,
              maxLength: 60,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
              style: const TextStyle(fontSize: 18),
              decoration: InputDecoration(
                hintText: context.tr('area_hint'),
                counterText: '',
                prefixIcon: const Icon(Icons.place_outlined),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(kRadiusM),
                ),
              ),
            ),
            const SizedBox(height: kSpaceM),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: context.accent,
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: _name.text.trim().isEmpty ? null : _submit,
              child: Text(
                context.tr('show_workers'),
                style: const TextStyle(fontSize: 16),
              ),
            ),
            const SizedBox(height: kSpaceS),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: _locating ? null : _locate,
              icon: _locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Icon(Icons.my_location),
              label: Text(
                context.tr('use_my_location'),
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
