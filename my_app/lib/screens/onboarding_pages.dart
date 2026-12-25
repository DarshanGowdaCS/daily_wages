import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../account_ui.dart';
import '../app_state.dart';
import '../models.dart';
import '../photo_picker.dart';
import '../profile_widgets.dart';
import '../theme.dart';
import 'account/profile_photo.dart';
import 'session.dart';

/// The name as it will be saved: edges trimmed, runs of spaces collapsed.
String cleanName(String raw) => raw.trim().replaceAll(RegExp(r'\s+'), ' ');

const maxNameLength = 60;

/// True for a name that has at least one letter (any script) and is not
/// absurdly long. Digits and punctuation alone are not names.
bool isValidName(String raw) {
  final name = cleanName(raw);
  return name.isNotEmpty &&
      name.runes.length <= maxNameLength &&
      RegExp(r'\p{L}', unicode: true).hasMatch(name);
}

/// Step after the first verified code: asks for the person's name (or the
/// business name). Saved on the server before moving on, and the typed text is
/// kept if saving fails.
class NamePage extends StatefulWidget {
  const NamePage({super.key});

  @override
  State<NamePage> createState() => _NamePageState();
}

class _NamePageState extends State<NamePage> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _tooLong => cleanName(_name.text).runes.length > maxNameLength;

  Future<void> _save() async {
    if (_busy || !isValidName(_name.text)) return;
    final app = context.app;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await app.saveRegistrationName(cleanName(_name.text));
    } on Object catch (e) {
      if (!mounted) return;
      final message = handleAccountError(context, e);
      setState(() {
        _busy = false;
        _error = message ?? context.tr('ob_save_failed');
      });
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => screenAfterLogin(app)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final business = context.app.role == UserRole.business;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            kSpaceL,
            kSpaceXL,
            kSpaceL,
            kSpaceL,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.tr(
                    business ? 'ob_business_name_title' : 'ob_name_title',
                  ),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: kText,
                  ),
                ),
              ),
              const SizedBox(height: kSpaceL),
              TextField(
                key: const Key('name_field'),
                controller: _name,
                autofocus: true,
                enabled: !_busy,
                keyboardType: TextInputType.name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.name],
                inputFormatters: [LengthLimitingTextInputFormatter(200)],
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _save(),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  hintText: context.tr(
                    business ? 'ob_business_name_hint' : 'ob_name_hint',
                  ),
                  errorText:
                      _error ??
                      (_tooLong ? context.tr('ob_name_invalid') : null),
                  errorMaxLines: 3,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.all(16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: kBorder),
                  ),
                ),
              ),
              const SizedBox(height: kSpaceL),
              ActionButton(
                label: context.tr('ob_continue'),
                loading: _busy,
                onPressed: isValidName(_name.text) ? _save : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Last registration step. Adding a photo is optional: Skip never blocks.
class PhotoPage extends StatefulWidget {
  const PhotoPage({super.key});

  @override
  State<PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<PhotoPage> {
  bool _picking = false;

  Future<void> _pick(PhotoSource source) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      await pickAndPreviewPhoto(context, source);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _finish() async {
    final app = context.app..finishOnboarding();
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => homeFor(app.role)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = context.app.avatarUrl;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            kSpaceL,
            kSpaceXL,
            kSpaceL,
            kSpaceL,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.tr('ob_photo_title'),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: kText,
                  ),
                ),
              ),
              const SizedBox(height: kSpaceS),
              Text(
                context.tr('ob_photo_help'),
                style: const TextStyle(fontSize: 15, color: kMuted),
              ),
              const SizedBox(height: kSpaceXL),
              Center(child: ProfileAvatar(imageUrl: url, size: 168)),
              const SizedBox(height: kSpaceXL),
              ActionButton(
                label: context.tr('ob_take_photo'),
                loading: _picking,
                onPressed: () => _pick(PhotoSource.camera),
              ),
              const SizedBox(height: kSpaceM),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _picking ? null : () => _pick(PhotoSource.gallery),
                child: Text(
                  context.tr('ob_choose_gallery'),
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              const SizedBox(height: kSpaceM),
              if (url == null)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: _picking ? null : _finish,
                  child: Text(
                    context.tr('ob_skip'),
                    style: const TextStyle(fontSize: 16),
                  ),
                )
              else
                ActionButton(
                  label: context.tr('ob_continue'),
                  onPressed: _picking ? null : _finish,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
