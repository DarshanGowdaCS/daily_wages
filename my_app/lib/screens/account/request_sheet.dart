import 'package:material_ui/material_ui.dart';

import '../../account_ui.dart';
import '../../app_state.dart';
import '../../theme.dart';

/// Bottom sheet that sends a short message to the server through [onSubmit]
/// (which returns an optional reference number) and shows the outcome.
Future<void> showRequestSheet(
  BuildContext context, {
  required String title,
  required String info,
  required Future<String?> Function(String message) onSubmit,
  bool askMessage = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _RequestForm(
      title: title,
      info: info,
      askMessage: askMessage,
      onSubmit: onSubmit,
    ),
  );
}

class _RequestForm extends StatefulWidget {
  const _RequestForm({
    required this.title,
    required this.info,
    required this.askMessage,
    required this.onSubmit,
  });

  final String title;
  final String info;
  final bool askMessage;
  final Future<String?> Function(String message) onSubmit;

  @override
  State<_RequestForm> createState() => _RequestFormState();
}

class _RequestFormState extends State<_RequestForm> {
  final _message = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  String? _reference;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _message.text.trim();
    if (widget.askMessage && text.isEmpty) {
      setState(() => _error = context.tr('rq_required'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ref = await widget.onSubmit(text);
      if (mounted) {
        setState(() {
          _busy = false;
          _sent = true;
          _reference = ref;
        });
      }
    } on Object catch (e) {
      if (!mounted) return;
      final message = handleAccountError(context, e);
      if (message == null) return;
      setState(() {
        _busy = false;
        _error = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          kSpaceL,
          0,
          kSpaceL,
          kSpaceL + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: kText,
                ),
              ),
              const SizedBox(height: kSpaceS),
              if (_sent) ...[
                const SizedBox(height: kSpaceS),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    context.tr('rq_received'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: kGreenDark,
                    ),
                  ),
                ),
                if (_reference != null) ...[
                  const SizedBox(height: 4),
                  SelectableText(
                    '${context.tr('reference')}: $_reference',
                    style: const TextStyle(fontSize: 15, color: kMuted),
                  ),
                ],
                const SizedBox(height: kSpaceL),
                ActionButton(
                  label: context.tr('done'),
                  onPressed: () => Navigator.pop(context),
                ),
              ] else ...[
                Text(
                  widget.info,
                  style: const TextStyle(fontSize: 15, color: kMuted),
                ),
                if (widget.askMessage) ...[
                  const SizedBox(height: kSpaceM),
                  TextField(
                    controller: _message,
                    enabled: !_busy,
                    minLines: 3,
                    maxLines: 6,
                    maxLength: 500,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: context.tr('rq_hint'),
                      alignLabelWithHint: true,
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: kSpaceS),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        fontSize: 14,
                        color: kRed,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: kSpaceM),
                ActionButton(
                  label: context.tr('submit'),
                  loading: _busy,
                  onPressed: _submit,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
