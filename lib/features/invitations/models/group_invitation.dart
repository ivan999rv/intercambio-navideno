import 'dart:math';

enum InvitationStatus { active, used, revoked }

class GroupInvitation {
  const GroupInvitation({
    required this.code,
    required this.expiresAt,
    required this.status,
  });

  final String code;
  final DateTime expiresAt;
  final InvitationStatus status;

  bool get expired => !expiresAt.isAfter(DateTime.now());
  bool get canAccept => status == InvitationStatus.active && !expired;

  String get label => switch (status) {
    InvitationStatus.used => 'Utilizada',
    InvitationStatus.revoked => 'Revocada',
    InvitationStatus.active => expired ? 'Vencida' : 'Activa',
  };
}

abstract final class InvitationCode {
  static const _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  static final _format = RegExp(r'^[A-Z2-7]{26}$');

  static String? normalize(String input) {
    if (input.length > 104) return null;
    final code = input.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    return _format.hasMatch(code) ? code : null;
  }

  static String generate() {
    final random = Random.secure();
    return List.generate(
      26,
      (_) => _alphabet[random.nextInt(_alphabet.length)],
    ).join();
  }

  static bool isInvitationLink(Uri uri) => uri.fragment
      .split('&')
      .any((part) => part == 'invite' || part.startsWith('invite='));

  static String? fromLink(Uri uri) {
    try {
      final value = Uri.splitQueryString(uri.fragment)['invite'];
      return value == null ? null : normalize(value);
    } on FormatException {
      return null;
    }
  }

  static Uri link(Uri origin, String code) => Uri(
    scheme: origin.scheme,
    host: origin.host,
    port: origin.hasPort ? origin.port : null,
    path: '/',
    fragment: 'invite=$code',
  );
}
