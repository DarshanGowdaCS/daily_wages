import 'package:material_ui/material_ui.dart';

import '../../account_ui.dart';
import '../../app_state.dart';
import '../../location_gate.dart';
import '../../photo_picker.dart';
import '../../profile_widgets.dart';
import '../../theme.dart';

enum _PhotoAction { camera, gallery, remove }

/// Bottom sheet with the picture choices, then the chosen flow.
Future<void> changeProfilePhoto(BuildContext context) async {
  final action = await showModalBottomSheet<_PhotoAction>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SheetOption(
            icon: Icons.photo_camera_outlined,
            label: ctx.tr('take_photo'),
            onTap: () => Navigator.pop(ctx, _PhotoAction.camera),
          ),
          _SheetOption(
            icon: Icons.photo_library_outlined,
            label: ctx.tr('choose_gallery'),
            onTap: () => Navigator.pop(ctx, _PhotoAction.gallery),
          ),
          if (ctx.app.avatarUrl != null)
            _SheetOption(
              icon: Icons.delete_outline,
              label: ctx.tr('remove_photo'),
              color: kRed,
              onTap: () => Navigator.pop(ctx, _PhotoAction.remove),
            ),
          const SizedBox(height: kSpaceS),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case _PhotoAction.camera:
      await pickAndPreviewPhoto(context, PhotoSource.camera);
    case _PhotoAction.gallery:
      await pickAndPreviewPhoto(context, PhotoSource.gallery);
    case _PhotoAction.remove:
      await _remove(context);
  }
}

class _SheetOption extends StatelessWidget {
  const _SheetOption({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = kText,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minTileHeight: 56,
      leading: Icon(icon, color: color),
      title: Text(
        label,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
      onTap: onTap,
    );
  }
}

/// Picks a picture, previews it and uploads it on Save. Returns true once the
/// server has stored it. Permission denial and bad files show their own
/// message and return false, so callers can offer another way.
Future<bool> pickAndPreviewPhoto(
  BuildContext context,
  PhotoSource source,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final tr = context.tr;
  try {
    final photo = await photoPicker.pick(source);
    if (photo == null || !context.mounted) return false;
    final saved = await navigator.push<bool>(
      MaterialPageRoute<bool>(builder: (_) => PhotoPreviewScreen(photo: photo)),
    );
    if (saved == true) _snack(messenger, tr('photo_updated'));
    return saved == true;
  } on PhotoPermissionDenied {
    if (!context.mounted) return false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(ctx.tr('photo_perm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.tr('cancel')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              locationAccess.openAppSettings();
            },
            child: Text(ctx.tr('open_settings')),
          ),
        ],
      ),
    );
    return false;
  } on PhotoInvalid {
    _snack(messenger, tr('photo_bad'));
    return false;
  } on Object {
    _snack(messenger, tr('err_generic'));
    return false;
  }
}

Future<void> _remove(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final app = context.app;
  final tr = context.tr;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        ctx.tr('remove_photo'),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(ctx.tr('cancel')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kRed),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ctx.tr('remove_photo')),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await app.accountApi.removeProfilePhoto();
    app.setAvatarUrl(null);
    _snack(messenger, tr('photo_removed'));
  } on Object catch (e) {
    if (!context.mounted) return;
    final message = handleAccountError(context, e);
    if (message != null) _snack(messenger, message);
  }
}

void _snack(ScaffoldMessengerState messenger, String message) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(behavior: SnackBarBehavior.floating, content: Text(message)),
    );
}

/// Shows the chosen picture as it will appear, and uploads it on Save.
/// Pops true once the server has stored it.
class PhotoPreviewScreen extends StatefulWidget {
  const PhotoPreviewScreen({super.key, required this.photo});

  final PickedPhoto photo;

  @override
  State<PhotoPreviewScreen> createState() => _PhotoPreviewScreenState();
}

class _PhotoPreviewScreenState extends State<PhotoPreviewScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final app = context.app;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final url = await app.accountApi.uploadProfilePhoto(
        widget.photo.bytes,
        mimeType: widget.photo.mimeType,
      );
      app.setAvatarUrl(url);
      if (mounted) Navigator.pop(context, true);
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
    return AccountScaffold(
      title: context.tr('preview'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: kSpaceL),
          Center(
            child: ClipOval(
              child: Image.memory(
                widget.photo.bytes,
                width: 220,
                height: 220,
                cacheWidth: (220 * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ProfileAvatar(size: 220),
              ),
            ),
          ),
          const SizedBox(height: kSpaceXL),
          if (_error != null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: kRed,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: kSpaceM),
          ],
          ActionButton(
            label: _error == null
                ? context.tr('save')
                : context.tr('try_again'),
            loading: _busy,
            onPressed: _save,
          ),
          const SizedBox(height: kSpaceS),
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: Text(context.tr('cancel')),
          ),
        ],
      ),
    );
  }
}
