import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/features/exchanges/models/exchange_participation.dart';
import 'package:intercambio_navideno/features/profiles/personal_details.dart';

void main() {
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
