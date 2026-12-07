import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/toco_app.dart';
import 'package:intercambio_navideno/features/auth/controllers/auth_controller.dart';
import 'package:intercambio_navideno/features/home/home_page.dart';
import 'package:intercambio_navideno/features/welcome/welcome_animation.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_auth_repository.dart';

TocoApp _toco({required Future<void> Function() initialize}) => TocoApp(
  initialize: initialize,
  createSession: () =>
      AuthController(FakeAuthRepository(initialUser: verifiedUser)),
);

void main() {
  final welcome = find.byType(WelcomeAnimation);
  final home = find.byType(HomePage);
  final prompt = find.text('¿Quién te');
  final questionMark = find.text('?');
  final tagline = find.text('La sorpresa comienza aquí.');

  Finder inWelcome(Finder child) =>
      find.descendant(of: welcome, matching: child);

  double opacityOf(WidgetTester tester, Finder child) => tester
      .widget<Opacity>(
        find.ancestor(of: child, matching: find.byType(Opacity)).first,
      )
      .opacity;

  testWidgets('reproduce la secuencia y espera a Firebase antes de entrar', (
    tester,
  ) async {
    final startup = Completer<void>();
    await tester.pumpWidget(_toco(initialize: () => startup.future));

    final logo = inWelcome(find.byType(Image));
    expect(welcome, findsOneWidget);
    expect(opacityOf(tester, inWelcome(prompt)), closeTo(0, .0001));
    expect(opacityOf(tester, logo), closeTo(0, .0001));
    expect(opacityOf(tester, inWelcome(tagline)), closeTo(0, .0001));
    expect(home, findsNothing);

    await tester.pump(const Duration(milliseconds: 600));
    expect(opacityOf(tester, inWelcome(prompt)), closeTo(1, .0001));
    expect(opacityOf(tester, logo), closeTo(0, .0001));

    await tester.pump(const Duration(milliseconds: 400));
    expect(opacityOf(tester, logo), inExclusiveRange(.2, .8));

    await tester.pump(const Duration(milliseconds: 400));
    expect(opacityOf(tester, logo), closeTo(1, .0001));
    expect(opacityOf(tester, inWelcome(questionMark)), closeTo(1, .0001));
    final originalCenter = tester.getCenter(logo);

    await tester.pump(const Duration(milliseconds: 800));
    expect(opacityOf(tester, inWelcome(prompt)), closeTo(0, .0001));
    expect(opacityOf(tester, inWelcome(questionMark)), closeTo(0, .0001));
    expect(tester.getCenter(logo).dy, lessThan(originalCenter.dy));
    expect(opacityOf(tester, inWelcome(tagline)), closeTo(0, .0001));

    await tester.pump(const Duration(milliseconds: 600));
    expect(opacityOf(tester, inWelcome(tagline)), closeTo(1, .0001));
    await tester.pump(const Duration(milliseconds: 400));
    expect(home, findsNothing);
    expect(opacityOf(tester, inWelcome(tagline)), closeTo(1, .0001));
    expect(find.byType(CircularProgressIndicator), findsNothing);

    startup.complete();
    await tester.pumpAndSettle();
    expect(home, findsOneWidget);
    expect(welcome, findsNothing);
  });

  testWidgets('transita al inicio al completar la bienvenida y no la repite', (
    tester,
  ) async {
    await tester.pumpWidget(_toco(initialize: () async {}));
    await tester.pump(const Duration(milliseconds: 2800));
    expect(welcome, findsOneWidget);
    expect(home, findsNothing);

    await tester.pump(const Duration(milliseconds: 151));
    expect(welcome, findsOneWidget);
    expect(home, findsOneWidget);
    expect(opacityOf(tester, inWelcome(tagline)), closeTo(1, .0001));

    await tester.pump(WelcomeAnimation.transitionDuration);
    await tester.pumpAndSettle();
    expect(welcome, findsNothing);

    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(builder: (_) => const Text('Otra pantalla')),
      ),
    );
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(home, findsOneWidget);
    expect(welcome, findsNothing);
  });

  testWidgets(
    'centra el dibujo y su signo sin superposición en móvil y escritorio',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final startup = Completer<void>();
      await tester.pumpWidget(_toco(initialize: () => startup.future));
      await tester.pump(const Duration(milliseconds: 1400));

      final logo = inWelcome(find.byType(Image));
      Rect visibleArtwork() {
        final canvas = tester.getRect(logo);
        return Rect.fromLTRB(
          canvas.left + canvas.width * 296 / 2172,
          canvas.top,
          canvas.left + canvas.width * 1866 / 2172,
          canvas.bottom,
        );
      }

      for (final (viewport, canvasWidth, textScale) in [
        (const Size(320, 640), 272.0, 1.0),
        (const Size(320, 640), 272.0, 2.0),
        (const Size(1440, 900), 320.0, 1.0),
      ]) {
        tester.view.physicalSize = viewport;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        await tester.pump();
        final artwork = visibleArtwork();
        final mark = tester.getRect(inWelcome(questionMark));
        expect(tester.getSize(logo), Size(canvasWidth, canvasWidth / 3));
        expect(mark.left - artwork.right, inInclusiveRange(3.9, 4.1));
        expect(
          (artwork.left + mark.right) / 2,
          closeTo(viewport.width / 2, .5),
        );
        expect(tester.takeException(), isNull);
      }

      await tester.pump(const Duration(milliseconds: 800));
      expect(opacityOf(tester, inWelcome(questionMark)), 0);
      expect(visibleArtwork().center.dx, closeTo(720, .5));
    },
  );

  testWidgets(
    'muestra el fallo y permite reintentar sin repetir la animación',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 260);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final firstAttempt = Completer<void>();
      final retryAttempt = Completer<void>();
      var attempts = 0;
      await tester.pumpWidget(
        _toco(
          initialize: () =>
              ++attempts == 1 ? firstAttempt.future : retryAttempt.future,
        ),
      );
      await tester.pump(const Duration(milliseconds: 750));
      firstAttempt.completeError(StateError('Fallo simulado'));
      await tester.pumpAndSettle();

      expect(find.text('No se pudo iniciar Tocó.'), findsOneWidget);
      expect(home, findsNothing);
      final retry = find.text('Reintentar');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(retry, findsNothing);
      expect(welcome, findsNothing);
      expect(home, findsNothing);

      retryAttempt.complete();
      await tester.pumpAndSettle();
      expect(home, findsOneWidget);
    },
  );

  testWidgets('respeta movimiento reducido y espera a Firebase', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final startup = Completer<void>();

    await tester.pumpWidget(_toco(initialize: () => startup.future));
    expect(welcome, findsNothing);
    expect(tagline, findsOneWidget);
    expect(home, findsNothing);

    startup.complete();
    await tester.pumpAndSettle();
    expect(home, findsOneWidget);
    expect(welcome, findsNothing);
  });

  testWidgets('se adapta a pantallas pequeñas con texto al 200 %', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(280, 360);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final startup = Completer<void>();

    await tester.pumpWidget(_toco(initialize: () => startup.future));
    await tester.pump(const Duration(milliseconds: 1400));
    expect(opacityOf(tester, inWelcome(prompt)), closeTo(1, .0001));
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(360, 232);
    await tester.pump(const Duration(milliseconds: 1400));
    expect(opacityOf(tester, inWelcome(tagline)), closeTo(1, .0001));
    expect(tester.takeException(), isNull);

    startup.complete();
    await tester.pumpAndSettle();
    expect(home, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
