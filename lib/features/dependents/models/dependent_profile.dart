class DependentProfile {
  const DependentProfile({
    required this.id,
    required this.displayName,
    required this.active,
    this.age,
  });

  final String id;
  final String displayName;
  final bool active;
  final int? age;

  static const maxNameLength = 120;
  static const maxAge = 120;

  static String? validateName(String? value) {
    final name = (value ?? '').trim();
    if (name.isEmpty) return 'Escribe el nombre.';
    if (name.length > maxNameLength || name.contains(RegExp(r'[\r\n]'))) {
      return 'Escribe el nombre en una sola línea, con hasta 120 caracteres.';
    }
    return null;
  }

  static String? validateAge(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return null;
    final age = int.tryParse(text);
    if (!RegExp(r'^\d+$').hasMatch(text) || age == null || age > maxAge) {
      return 'Escribe una edad entera entre 0 y 120.';
    }
    return null;
  }
}

class LinkedParticipant {
  const LinkedParticipant({
    required this.id,
    required this.dependentId,
    required this.guardianUid,
    required this.displayName,
    required this.linkedAt,
  });

  final String id;
  final String dependentId;
  final String guardianUid;
  final String displayName;
  final DateTime linkedAt;
}
