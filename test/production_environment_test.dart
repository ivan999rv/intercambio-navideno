import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/toco_environment.dart';

void main() {
  test('Google usa el mismo dominio solo en el Hosting oficial HTTPS', () {
    final official = Uri.parse('https://toco-aaae8.web.app/#invite=ABC');
    expect(
      sameOriginAuthDomain(official, TocoEnvironment.production),
      tocoWebHost,
    );
    expect(sameOriginAuthDomain(official, TocoEnvironment.local), isNull);
    for (final origin in [
      'http://toco-aaae8.web.app',
      'https://toco-aaae8.web.app:5000',
      'https://toco-aaae8.firebaseapp.com',
      'https://toco-aaae8.web.app.example.com',
    ]) {
      expect(
        sameOriginAuthDomain(Uri.parse(origin), TocoEnvironment.production),
        isNull,
      );
    }
  });
}
