enum ProfileSection {
  identity('Sobre mí'),
  tastes('Gustos y pasatiempos'),
  sizes('Tallas'),
  gifts('Lista de regalos');

  const ProfileSection(this.label);
  final String label;
}

enum ProfileField {
  avatar('Avatar', ProfileSection.identity),
  age('Edad', ProfileSection.identity),
  about('Sobre mí', ProfileSection.identity),
  likes('Gustos', ProfileSection.tastes),
  hobbies('Pasatiempos', ProfileSection.tastes),
  colors('Colores favoritos', ProfileSection.tastes, 47),
  clothing('Talla de ropa', ProfileSection.sizes, 32),
  pants('Talla de pantalón', ProfileSection.sizes, 32),
  shoeSize('Talla de calzado', ProfileSection.sizes, 16),
  shoeSystem('Sistema de calzado', ProfileSection.sizes, 2),
  wishlist('Lista de deseos', ProfileSection.gifts),
  ideas('Ideas de regalos', ProfileSection.gifts),
  avoid('Regalos que prefiere no recibir', ProfileSection.gifts);

  const ProfileField(this.label, this.section, [this.limit = 500]);
  final String label;
  final ProfileSection section;
  final int limit;
}

enum ProfileAvatar {
  cherry('Iniciales cereza'),
  gold('Iniciales doradas'),
  green('Iniciales verdes'),
  blue('Iniciales azules'),
  gift('Regalo'),
  leaf('Hoja'),
  star('Estrella'),
  heart('Corazón'),
  google('Foto de Google');

  const ProfileAvatar(this.label);
  final String label;
}

const shoeSystems = ['MX', 'US', 'EU', 'UK', 'cm'];

class PersonalDetails {
  const PersonalDetails({this.values = const {}, this.shared = const {}});

  factory PersonalDetails.fromMap(Map<Object?, Object?>? document) {
    final values = document?['values'];
    final shared = document?['shared'];
    return PersonalDetails(
      values: {
        if (values is Map)
          for (final field in ProfileField.values)
            if (values[field.name] case final Object value)
              if (field == ProfileField.age ? value is int : value is String)
                field: value,
      },
      shared: {
        if (shared is List)
          for (final field in ProfileField.values)
            if (shared.contains(field.name)) field,
      },
    );
  }

  final Map<ProfileField, Object> values;
  final Set<ProfileField> shared;

  String text(ProfileField field) => values[field]?.toString() ?? '';
  ProfileAvatar get avatar => ProfileAvatar.values.firstWhere(
    (avatar) => avatar.name == text(ProfileField.avatar),
    orElse: () => ProfileAvatar.cherry,
  );

  PersonalDetails apply(ProfileChanges changes) {
    final updated = {...values};
    final access = {...shared};
    for (final entry in changes.values.entries) {
      if (entry.value case final Object value) {
        updated[entry.key] = value;
      } else {
        updated.remove(entry.key);
      }
    }
    for (final entry in changes.visibility.entries) {
      if (entry.value) {
        access.add(entry.key);
      } else {
        access.remove(entry.key);
      }
    }
    return PersonalDetails(values: updated, shared: access);
  }

  static String? googlePhoto(String? candidate) {
    if (candidate == null || candidate.length > 2048) return null;
    final uri = Uri.tryParse(candidate);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        !RegExp(r'^lh[1-6]\.googleusercontent\.com$').hasMatch(uri.host)) {
      return null;
    }
    return candidate;
  }
}

typedef ProfileChanges = ({
  Map<ProfileField, Object?> values,
  Map<ProfileField, bool> visibility,
});
