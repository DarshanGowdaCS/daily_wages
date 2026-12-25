import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'theme.dart';

/// Round profile picture, or a default avatar when there is none. When
/// [onEdit] is given a camera badge is shown and the whole avatar is tappable.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, this.imageUrl, this.size = 96, this.onEdit});

  final String? imageUrl;
  final double size;
  final VoidCallback? onEdit;

  Widget _fallback() => Container(
    color: kBlueLight,
    alignment: Alignment.center,
    child: Icon(Icons.person, size: size * 0.55, color: kBlue),
  );

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    final decodeWidth = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final picture = ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url == null
            ? _fallback()
            : url.startsWith('data:')
            ? Image.memory(
                UriData.parse(url).contentAsBytes(),
                fit: BoxFit.cover,
                cacheWidth: decodeWidth,
                errorBuilder: (_, _, _) => _fallback(),
              )
            : Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: decodeWidth,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _fallback(),
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : _fallback(),
              ),
      ),
    );
    if (onEdit == null) return picture;
    return Semantics(
      button: true,
      label: context.tr('change_photo'),
      child: InkResponse(
        onTap: onEdit,
        radius: size / 2 + 8,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            picture,
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: kBlue,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                ),
                child: const Icon(
                  Icons.photo_camera,
                  size: 16,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Picture, name and phone number at the top of the profile.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.name,
    required this.phone,
    this.imageUrl,
    this.onEditPhoto,
    this.onEditProfile,
  });

  final String name;
  final String phone;
  final String? imageUrl;
  final VoidCallback? onEditPhoto;
  final VoidCallback? onEditProfile;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(kSpaceL),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(kRadiusL),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: [
          ProfileAvatar(imageUrl: imageUrl, size: 104, onEdit: onEditPhoto),
          const SizedBox(height: kSpaceM),
          Semantics(
            header: true,
            child: Text(
              name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: kText,
              ),
            ),
          ),
          if (phone.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(phone, style: const TextStyle(fontSize: 15, color: kMuted)),
          ],
          if (onEditProfile != null) ...[
            const SizedBox(height: kSpaceM),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: onEditProfile,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(context.tr('edit_profile')),
            ),
          ],
        ],
      ),
    );
  }
}

/// A titled group of settings rows in one rounded card.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(kSpaceS, 0, kSpaceS, kSpaceS),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: kMuted,
                ),
              ),
            ),
          ),
        Material(
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kRadiusM),
            side: const BorderSide(color: kBorder),
          ),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 64),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One tappable settings row: icon, title, optional value, chevron.
class ProfileSettingsTile extends StatelessWidget {
  const ProfileSettingsTile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? kRed : kText;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: kSpaceM,
            vertical: 10,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: destructive ? const Color(0xFFFDECEC) : kBlueLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 20, color: destructive ? kRed : kBlue),
              ),
              const SizedBox(width: kSpaceM),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: const TextStyle(fontSize: 14, color: kMuted),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: kGrey),
            ],
          ),
        ),
      ),
    );
  }
}
