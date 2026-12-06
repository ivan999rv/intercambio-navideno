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
  bool get sharesByDefault => this != shoeSystem;
  final int limit;

  bool canShare(Object? value, {String? shoeMeasure}) {
    if (this == age) return value is int && value >= 0 && value <= 120;
    if (value is! String ||
        value.trim().isEmpty ||
        value.runes.length > limit) {
      return false;
    }
    return switch (this) {
      avatar => ProfileAvatar.values.any((choice) => choice.name == value),
      shoeSize => shoeSystems.contains(shoeMeasure),
      colors => RegExp(r'^#[0-9A-F]{6}(,#[0-9A-F]{6}){0,5}$').hasMatch(value),
      shoeSystem => false,
      _ => true,
    };
  }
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
  const PersonalDetails({
    this.values = const {},
    this.shared = const {},
    this.visibilitySet = const {},
  });

  factory PersonalDetails.fromMap(Map<Object?, Object?>? document) {
    final values = document?['values'];
    final shared = document?['shared'];
    final visibility = document?['visibilitySet'];
    return PersonalDetails(
      visibilitySet: {
        if (visibility is List)
          for (final field in ProfileField.values)
            if (visibility.contains(field.name)) field,
        if (document != null && visibility is! List)
          for (final field in ProfileField.values)
            if (field.sharesByDefault &&
                !(shared is List && shared.contains(field.name)))
              field,
      },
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
  final Set<ProfileField> shared, visibilitySet;

  bool mayStartSharing(ProfileField field, {bool hadExternalValue = false}) =>
      field.sharesByDefault &&
      !visibilitySet.contains(field) &&
      !values.containsKey(field) &&
      !hadExternalValue;

  bool sharesInEditor(ProfileField field, {bool hadExternalValue = false}) =>
      shared.contains(field) ||
      mayStartSharing(field, hadExternalValue: hadExternalValue);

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
    final choices = {
      ...visibilitySet,
      for (final field in values.keys)
        if (field.sharesByDefault && !shared.contains(field)) field,
      ...changes.visibility.keys,
    };
    for (final entry in changes.values.entries) {
      if (entry.value == null && !visibilitySet.contains(entry.key)) {
        access.remove(entry.key);
      }
      if (!changes.visibility.containsKey(entry.key) &&
          mayStartSharing(entry.key) &&
          entry.key.canShare(
            entry.value,
            shoeMeasure: updated[ProfileField.shoeSystem] as String?,
          )) {
        access.add(entry.key);
      }
    }
    for (final entry in changes.visibility.entries) {
      if (entry.value) {
        access.add(entry.key);
      } else {
        access.remove(entry.key);
      }
    }
    return PersonalDetails(
      values: updated,
      shared: access,
      visibilitySet: choices,
    );
  }

  PersonalDetails applyDependentAge({
    required int? previous,
    required int? age,
    bool? share,
  }) {
    final field = ProfileField.age;
    if (share != null) {
      return apply((values: const {}, visibility: {field: share}));
    }
    return PersonalDetails(
      values: values,
      shared: {
        for (final item in shared)
          if (item != field || age != null || visibilitySet.contains(field))
            item,
        if (field.canShare(age) &&
            mayStartSharing(field, hadExternalValue: previous != null))
          field,
      },
      visibilitySet: {
        ...visibilitySet,
        if (previous != null && !shared.contains(field)) field,
      },
    );
  }

  PersonalDetails applyDependentChanges(
    ProfileChanges changes, {
    required int? previousAge,
    required int? age,
  }) =>
      applyDependentAge(
        previous: previousAge,
        age: age,
        share: changes.visibility[ProfileField.age],
      ).apply((
        values: {
          for (final entry in changes.values.entries)
            if (entry.key != ProfileField.age) entry.key: entry.value,
        },
        visibility: {...changes.visibility}..remove(ProfileField.age),
      ));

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
