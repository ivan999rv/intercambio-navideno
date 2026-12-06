import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import 'personal_details.dart';

class ProfileAvatarBadge extends StatelessWidget {
  const ProfileAvatarBadge({
    required this.name,
    this.avatar = ProfileAvatar.cherry,
    this.photoUrl,
    this.size = 48,
    super.key,
  });

  final String name;
  final ProfileAvatar avatar;
  final String? photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty);
    final initials = parts
        .take(2)
        .map((part) => String.fromCharCode(part.runes.first))
        .join()
        .toUpperCase();
    final (background, foreground, icon) = switch (avatar) {
      ProfileAvatar.gold => (TocoPalette.goldSoft, TocoPalette.goldInk, null),
      ProfileAvatar.green => (
        TocoPalette.successSoft,
        TocoPalette.success,
        null,
      ),
      ProfileAvatar.blue => (
        const Color(0xFFE9EEF8),
        const Color(0xFF354F7C),
        null,
      ),
      ProfileAvatar.gift => (
        TocoPalette.goldSoft,
        TocoPalette.goldInk,
        Icons.card_giftcard_outlined,
      ),
      ProfileAvatar.leaf => (
        TocoPalette.successSoft,
        TocoPalette.success,
        Icons.eco_outlined,
      ),
      ProfileAvatar.star => (
        TocoPalette.goldSoft,
        TocoPalette.goldInk,
        Icons.star_outline,
      ),
      ProfileAvatar.heart => (
        TocoPalette.cherrySoft,
        TocoPalette.cherry,
        Icons.favorite_outline,
      ),
      _ => (TocoPalette.cherrySoft, TocoPalette.cherry, null),
    };
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Padding(
        padding: const EdgeInsets.all(TocoSpace.sm),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: icon != null || initials.isEmpty
              ? Icon(
                  icon ?? Icons.person_outline,
                  size: size * .5,
                  color: foreground,
                )
              : Text(
                  initials,
                  style: TextStyle(
                    color: foreground,
                    fontSize: size * .38,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
      ),
    );
    final photo = avatar == ProfileAvatar.google
        ? PersonalDetails.googlePhoto(photoUrl)
        : null;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: photo == null
            ? placeholder
            : ClipOval(
                child: Image.network(
                  photo,
                  fit: BoxFit.cover,
                  webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                  errorBuilder: (_, _, _) => placeholder,
                ),
              ),
      ),
    );
  }
}
