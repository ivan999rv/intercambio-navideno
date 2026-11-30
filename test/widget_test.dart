import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/toco_app.dart';

void main() {
  testWidgets('muestra la marca mientras inicia y al completar', (
    tester,
  ) async {
    final startup = Completer<void>();
    await tester.pumpWidget(TocoApp(initialize: () => startup.future));

    expect(find.text('La sorpresa comienza aquí'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    startup.complete();
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Reintentar'), findsNothing);
  });

  testWidgets('permite reintentar un arranque fallido en pantalla pequeña', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    var attempts = 0;

    await tester.pumpWidget(
      TocoApp(
        initialize: () async {
          attempts++;
          if (attempts == 1) throw StateError('Fallo simulado');
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No se pudo iniciar Tocó.'), findsOneWidget);
    final retry = find.text('Reintentar');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(retry, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
