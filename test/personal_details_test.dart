import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/features/exchanges/models/exchange_participation.dart';
import 'package:intercambio_navideno/features/profiles/personal_details.dart';

void main() {
  test('los campos opcionales válidos se comparten sin registrar una elección manual', () {
    const empty = PersonalDetails();
    final first = empty.apply((
      values: {
        ProfileField.age: 8,
        ProfileField.avatar: 'gold',
        ProfileField.about: 'Le gusta dibujar',
        ProfileField.likes: '',
        ProfileField.avoid: '  ',
        ProfileField.shoeSize: '18',
        ProfileField.shoeSystem: 'MX',
      },
      visibility: const <ProfileField, bool>{},
    ));
    expect(first.shared, {
      ProfileField.age,
      ProfileField.avatar,
      ProfileField.about,
      ProfileField.shoeSize,
    });
    expect(first.visibilitySet, isEmpty);

    final private = first.apply((
      values: const <ProfileField, Object?>{},
      visibility: {ProfileField.age: false},
    ));
    final removed = private.apply((
      values: {ProfileField.age: null},
      visibility: const <ProfileField, bool>{},
    ));
    final rewritten = removed.apply((
      values: {ProfileField.age: 9},
      visibility: const <ProfileField, bool>{},
    ));
    expect(rewritten.shared, isNot(contains(ProfileField.age)));
    expect(rewritten.visibilitySet, contains(ProfileField.age));
  });

  test('la primera edad de una persona a cargo se comparte y la edad anterior conserva su privacidad', () {
    const blank = PersonalDetails();
    expect(
      blank.applyDependentAge(previous: null, age: 6).shared,
      contains(ProfileField.age),
    );
    final historical = blank.applyDependentAge(previous: 6, age: null);
    expect(
      historical.applyDependentAge(previous: null, age: 7).shared,
      isEmpty,
    );
    final legacy = PersonalDetails.fromMap({
      'values': {'about': 'anterior'},
      'shared': [],
    });
    expect(
      legacy.apply((
        values: {ProfileField.age: 13},
        visibility: const <ProfileField, bool>{},
      )).shared,
      isEmpty,
    );
  });

  test('los campos nuevos se muestran compartidos y los privados conservan su decisión', () {
    final initial = PersonalDetails.fromMap({
      'values': {'likes': 'Privado'},
      'shared': <String>[],
      'visibilitySet': ['ideas'],
    });
    expect(initial.sharesInEditor(ProfileField.hobbies), isTrue);
    expect(initial.sharesInEditor(ProfileField.likes), isFalse);
    expect(initial.sharesInEditor(ProfileField.ideas), isFalse);
    expect(initial.sharesInEditor(ProfileField.age), isTrue);
    final updated = initial.apply((
      values: <ProfileField, Object?>{},
      visibility: {ProfileField.hobbies: false},
    ));
    expect(updated.visibilitySet, {
      ProfileField.ideas,
      ProfileField.hobbies,
      ProfileField.likes,
    });
    final cleared = updated.apply((
      values: {ProfileField.likes: null},
      visibility: <ProfileField, bool>{},
    ));
    expect(cleared.sharesInEditor(ProfileField.likes), isFalse);
    expect(updated.sharesInEditor(ProfileField.hobbies), isFalse);
  });

  test('un perfil anterior empieza vacío y una edición conserva las otras secciones', () {
    final initial = PersonalDetails.fromMap(null);
    expect(initial.avatar, ProfileAvatar.cherry);
    expect(initial.shared, isEmpty);
    final edited = initial.apply((
      values: {ProfileField.wishlist: 'Libros', ProfileField.age: 30},
      visibility: {ProfileField.wishlist: true},
    ));
    final revoked = edited.apply((
      values: {ProfileField.age: null},
      visibility: {ProfileField.wishlist: false},
    ));
    expect(revoked.text(ProfileField.wishlist), 'Libros');
    expect(revoked.values.containsKey(ProfileField.age), isFalse);
    expect(revoked.shared, isEmpty);
  });

  test('el avatar de Google solo admite el origen HTTPS permitido', () {
    expect(
      PersonalDetails.googlePhoto('https://lh3.googleusercontent.com/a'),
      isNotNull,
    );
    expect(
      PersonalDetails.googlePhoto(
        'https://lh3.googleusercontent.com.ejemplo.test/a',
      ),
      isNull,
    );
    expect(
      PersonalDetails.googlePhoto('http://lh3.googleusercontent.com/a'),
      isNull,
    );
    expect(
      PersonalDetails.googlePhoto('https://user@lh3.googleusercontent.com/a'),
      isNull,
    );
  });

  test('una preferencia ausente, una explícitamente vacía y un documento anterior se distinguen', () {
    final legacy = GiftPreferences.fromMap({'likes': 'Libros', 'ideas': ''});
    expect(legacy.value(GiftField.ideas), '');
    expect(legacy.value(GiftField.avoid), isNull);
    expect(legacy.shared, {GiftField.likes, GiftField.ideas});
    final modern = GiftPreferences.fromMap({
      'likes': 'Libros',
      'shared': <String>[],
    });
    expect(modern.value(GiftField.likes), 'Libros');
    expect(modern.shared, isEmpty);
  });
}
