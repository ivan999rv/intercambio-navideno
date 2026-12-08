import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/toco_environment.dart';
import 'package:intercambio_navideno/core/services/shared_subscription.dart';
import 'package:intercambio_navideno/features/groups/repositories/workspace_repository.dart';

void main() {
  test(
    'la campana comparte una suscripción y descarta su último valor al salir',
    () async {
      var additions = 0, removals = 0;
      late StreamController<int> upstream;
      final shared = shareLatest(() {
        additions++;
        upstream = StreamController<int>(onCancel: () => removals++);
        return upstream.stream;
      });
      final first = <int>[], second = <int>[];
      final home = shared.listen(first.add);
      upstream.add(1);
      await Future<void>.delayed(Duration.zero);
      final page = shared.listen(second.add);
      upstream.add(2);
      await Future<void>.delayed(Duration.zero);
      expect(additions, 1);
      expect(first, [1, 2]);
      expect(second, [1, 2]);
      await page.cancel();
      expect(removals, 0);
      await home.cancel();
      expect(removals, 1);
      final nextSession = <int>[];
      final next = shared.listen(nextSession.add);
      await Future<void>.delayed(Duration.zero);
      expect(nextSession, isEmpty);
      expect(additions, 2);
      await next.cancel();
    },
  );

  test('la ventana usa una fila adicional y conserva contenido y orden de la consulta', () {
    const size = exchangePageSize;
    final first = ExchangePage.window(
      List.generate(size + 1, (index) => index),
      size,
    );
    expect(first.items, List.generate(size, (index) => index));
    expect(first.hasMore, true);
    final next = ExchangePage.window(
      List.generate(size + 3, (index) => index),
      size * 2,
    );
    expect(next.items, hasLength(size + 3));
    expect(next.hasMore, false);
  });

  test('entorno mixto o implícito bloquea la inicialización', () {
    expect(resolveTocoEnvironment('local'), TocoEnvironment.local);
    expect(
      resolveTocoEnvironment('', legacyLocal: true),
      TocoEnvironment.local,
    );
    expect(resolveTocoEnvironment('production'), TocoEnvironment.production);
    expect(
      () => resolveTocoEnvironment('production', legacyLocal: true),
      throwsStateError,
    );
    expect(() => resolveTocoEnvironment(''), throwsStateError);
  });
}
