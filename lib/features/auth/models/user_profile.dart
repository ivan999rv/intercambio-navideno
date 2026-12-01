import 'auth_user.dart';

class UserProfile {
  const UserProfile({
    required this.uid,
    required this.displayName,
    required this.email,
    this.photoUrl,
    this.createdAt,
    this.updatedAt,
  });

  factory UserProfile.fromUser(AuthUser user) => UserProfile(
    uid: user.uid,
    displayName: String.fromCharCodes(
      (user.displayName ?? '').trim().runes.take(120),
    ),
    email: user.email,
    photoUrl: httpsPhotoUrl(user.photoUrl),
  );

  static String? httpsPhotoUrl(String? value) {
    if (value == null || value.length > 2048) return null;
    final uri = Uri.tryParse(value);
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? value
        : null;
  }

  final String uid;
  final String displayName;
  final String email;
  final String? photoUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;
}
