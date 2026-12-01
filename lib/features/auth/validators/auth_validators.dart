abstract final class AuthValidators {
  static const passwordRequirements = 'Usa al menos 8 caracteres.';

  static String? name(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return 'Introduce tu nombre completo.';
    if (trimmed.runes.length > 120) return 'Usa un máximo de 120 caracteres.';
    return null;
  }

  static String? email(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return 'Introduce tu correo electrónico.';
    if (trimmed.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(trimmed)) {
      return 'Introduce un correo electrónico válido.';
    }
    return null;
  }

  static String? existingPassword(String? value) =>
      value == null || value.isEmpty ? 'Introduce tu contraseña.' : null;

  static String? newPassword(String? value) =>
      (value?.runes.length ?? 0) < 8 ? passwordRequirements : null;

  static String? confirmation(String? value, String password) =>
      value == null || value.isEmpty
      ? 'Confirma tu contraseña.'
      : value != password
      ? 'Las contraseñas no coinciden.'
      : null;
}
