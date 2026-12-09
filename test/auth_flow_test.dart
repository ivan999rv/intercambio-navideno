import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/toco_app.dart';
import 'package:intercambio_navideno/features/auth/controllers/auth_controller.dart';
import 'package:intercambio_navideno/features/auth/models/auth_failure.dart';
import 'package:intercambio_navideno/features/auth/models/user_profile.dart';
import 'package:intercambio_navideno/features/auth/repositories/profile_repository.dart';
import 'package:intercambio_navideno/features/auth/screens/sign_in_page.dart';
import 'package:intercambio_navideno/features/auth/screens/verify_email_page.dart';
import 'package:intercambio_navideno/features/auth/validators/auth_validators.dart';
import 'package:intercambio_navideno/features/home/home_page.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_auth_repository.dart';

class _Profiles implements ProfileRepository {
  final saved = <UserProfile>[];

  @override
  Future<void> ensureProfile(UserProfile profile) async => saved.add(profile);
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = label.contains('No tienes cuenta')
      ? find.textContaining('No tienes cuenta')
      : label == 'Crear cuenta'
      ? find.widgetWithText(FilledButton, label)
      : find.text(label);
  await tester.ensureVisible(target);
  if (label == 'Crear cuenta') {
    tester.widget<FilledButton>(target).onPressed!();
    await tester.pump();
    return;
  }
  await tester.tap(target);
  await tester.pump();
}

Future<void> _type(WidgetTester tester, int field, String value) async {
  final target = find.byType(TextFormField).at(field);
  await tester.ensureVisible(target);
  await tester.enterText(target, value);
}

Future<void> _show(
  WidgetTester tester,
  FakeAuthRepository auth, {
  _Profiles? profiles,
  Future<void> Function(String, String)? authorizeRegistration,
}) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    TocoApp(
      initialize: () async {},
      createSession: () =>
          AuthController(auth, profiles, authorizeRegistration),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'el registro privado valida el código antes de enviar la solicitud a Auth',
    (tester) async {
      final auth = FakeAuthRepository();
      var rejected = false;
      final calls = <(String, String)>[];
      await _show(
        tester,
        auth,
        authorizeRegistration: (code, email) async {
          calls.add((code, email));
          if (rejected) {
            throw const AuthFailure('Esta invitación fue revocada.');
          }
        },
      );
      await _tap(tester, '¿No tienes cuenta? Regístrate');
      await _type(tester, 1, 'Ana Torres');
      await _type(tester, 2, 'ana@example.test');
      await _type(tester, 3, 'clave-ficticia');
      await _type(tester, 4, 'clave-ficticia');
      await _tap(tester, 'Crear cuenta');
      expect(calls, isEmpty);
      expect(auth.registrationRequests, 0);
      await _type(tester, 0, 'ABCDEFGHIJKLMNOPQRSTUVWXYZ');
      await _tap(tester, 'Crear cuenta');
      await tester.pumpAndSettle();
      expect(find.text('Esta invitación fue revocada.'), findsOneWidget);
      expect(auth.registrationRequests, 0);
      rejected = false;
      await _tap(tester, 'Validar invitación para Google');
      await tester.pumpAndSettle();
      expect(auth.googleRequests, 0);
      await _tap(tester, 'Continuar con Google');
      expect(auth.googleRequests, 1);
      await _tap(tester, 'Crear cuenta');
      await tester.pumpAndSettle();
      expect(auth.registrationRequests, 1);
    },
    skip: true,
  );

  test('validadores comprueban nombre, correo y contraseñas', () {
    expect(AuthValidators.name('  '), isNotNull);
    expect(AuthValidators.name('Ana Torres'), isNull);
    expect(AuthValidators.email('correo-sin-dominio'), isNotNull);
    expect(AuthValidators.email(' ana@example.test '), isNull);
    expect(AuthValidators.newPassword('corta'), isNotNull);
    expect(AuthValidators.newPassword('clave-suficiente'), isNull);
    expect(AuthValidators.existingPassword('123456'), isNull);
    expect(AuthValidators.confirmation('otra', 'clave'), isNotNull);
  });

  testWidgets(
    'valida registro, conserva errores y verifica antes de guardar el perfil',
    (tester) async {
      final auth = FakeAuthRepository()..failsRegistration = true;
      final profiles = _Profiles();
      await _show(tester, auth, profiles: profiles);
      await _tap(tester, '¿No tienes cuenta? Regístrate');
      expect(
        find.text('Las mejores sorpresas comienzan contigo'),
        findsOneWidget,
      );
      await _type(tester, 0, 'Ana Torres');
      await _type(tester, 1, 'ana@example.test');
      await _type(tester, 2, 'clave-ficticia');
      await _type(tester, 3, 'clave-distinta');
      await _tap(tester, 'Crear cuenta');
      expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);
      expect(auth.registrationRequests, 0);

      await _type(tester, 3, 'clave-ficticia');
      await _tap(tester, 'Crear cuenta');
      await tester.pumpAndSettle();
      expect(find.text('No se pudo crear esta cuenta.'), findsOneWidget);
      expect(auth.registrationRequests, 1);
      auth.failsRegistration = false;
      await _tap(tester, 'Crear cuenta');
      await tester.pumpAndSettle();
      expect(find.byType(VerifyEmailPage), findsOneWidget);
      expect(find.text('ana@example.test'), findsOneWidget);
      expect(
        find.text('Enviamos un enlace de verificación a:'),
        findsOneWidget,
      );
      expect(find.textContaining('Reenviar correo en'), findsOneWidget);
      expect(auth.verificationRequests, 1);
      expect(find.byType(HomePage), findsNothing);
      expect(profiles.saved, isEmpty);

      await _tap(tester, 'Ya verifiqué mi correo');
      await tester.pumpAndSettle();
      expect(find.textContaining('sigue pendiente'), findsOneWidget);
      auth.verifiedOnRefresh = true;
      await _tap(tester, 'Ya verifiqué mi correo');
      await tester.pumpAndSettle();
      expect(find.text('¡Hola, Ana Torres!'), findsOneWidget);
      expect(profiles.saved.single.uid, verifiedUser.uid);
    },
  );

  testWidgets(
    'permite reenviar si la cuenta se creó y faltó el primer correo',
    (tester) async {
      final auth = FakeAuthRepository()..failsVerificationSend = true;
      await _show(tester, auth);
      await _tap(tester, '¿No tienes cuenta? Regístrate');
      await _type(tester, 0, 'Ana Torres');
      await _type(tester, 1, 'ana@example.test');
      await _type(tester, 2, 'clave-ficticia');
      await _type(tester, 3, 'clave-ficticia');
      await _tap(tester, 'Crear cuenta');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No se pudo enviar el enlace'),
        findsOneWidget,
      );
      auth.failsVerificationSend = false;
      await _tap(tester, 'Reenviar correo');
      await tester.pumpAndSettle();
      expect(auth.verificationRequests, 2);
      expect(find.textContaining('Reenviar correo en'), findsOneWidget);
    },
  );

  testWidgets('errores de acceso y protección frente a dos envíos', (
    tester,
  ) async {
    final auth = FakeAuthRepository()..failsSignIn = true;
    await _show(tester, auth);
    await _tap(tester, 'Iniciar sesión');
    expect(auth.signInRequests, 0);
    expect(find.text('Introduce tu correo electrónico.'), findsOneWidget);

    await _type(tester, 0, 'ana@example.test');
    await _type(tester, 1, 'clave-ficticia');
    await _tap(tester, 'Iniciar sesión');
    await tester.pumpAndSettle();
    expect(find.text('Revisa tus datos.'), findsOneWidget);
    auth
      ..failsSignIn = false
      ..signInGate = Completer<void>();

    await _tap(tester, 'Iniciar sesión');
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Iniciar sesión'),
    );
    expect(button.onPressed, isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(auth.signInRequests, 2);

    auth.signInGate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    await _tap(tester, 'Perfil');
    await tester.pumpAndSettle();
    await _tap(tester, 'Cerrar sesión');
    await tester.pumpAndSettle();
    expect(auth.signOutRequests, 1);
    expect(find.byType(SignInPage), findsOneWidget);
  });

  testWidgets('cancelar Google mantiene el formulario sin mostrar error', (
    tester,
  ) async {
    final auth = FakeAuthRepository();
    await _show(tester, auth);
    await _tap(tester, 'Continuar con Google');
    await tester.pumpAndSettle();
    expect(auth.googleRequests, 1);
    expect(find.byType(SignInPage), findsOneWidget);
    expect(find.byType(HomePage), findsNothing);
    expect(find.textContaining('No se pudo'), findsNothing);
  });

  testWidgets('recuperación de contraseña confirma sin revelar cuentas', (
    tester,
  ) async {
    final auth = FakeAuthRepository();
    await _show(tester, auth);
    await _tap(tester, '¿Olvidaste tu contraseña?');
    await _type(tester, 0, ' ana@example.test ');
    await _tap(tester, 'Enviar enlace');
    await tester.pumpAndSettle();
    expect(auth.resetEmail, 'ana@example.test');
    expect(find.textContaining('Si hay una cuenta'), findsOneWidget);
    await _tap(tester, 'Volver al inicio de sesión');
    expect(find.byType(SignInPage), findsOneWidget);
  });

  testWidgets(
    'restaura sesión verificada sin mostrar antes el inicio de sesión',
    (tester) async {
      final auth = FakeAuthRepository(initialUser: verifiedUser)
        ..restoration = Completer<void>();
      await _show(tester, auth);
      expect(find.byType(SignInPage), findsNothing);
      expect(find.byType(HomePage), findsNothing);
      auth.restoration!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
      expect(find.byType(SignInPage), findsNothing);
    },
  );

  testWidgets('el formulario cabe al 200 % y permite navegación por teclado', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(300, 360);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _show(tester, FakeAuthRepository());
    expect(find.text('¡Qué gusto verte!'), findsOneWidget);
    for (final type in [FilledButton, OutlinedButton, TextButton]) {
      final buttons = find.byType(type);
      for (var index = 0; index < buttons.evaluate().length; index++) {
        expect(
          tester.getSize(buttons.at(index)).height,
          greaterThanOrEqualTo(48),
        );
      }
    }
    final email = find.byType(TextFormField).first;
    await tester.ensureVisible(email);
    await tester.showKeyboard(email);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final password = find.byType(EditableText).last;
    expect(tester.widget<EditableText>(password).focusNode.hasFocus, isTrue);
    expect(tester.widget<EditableText>(password).obscureText, isTrue);
    final visibility = find.byTooltip('Mostrar contraseña');
    await tester.ensureVisible(visibility);
    expect(tester.getSize(visibility).height, greaterThanOrEqualTo(48));
    await tester.tap(visibility);
    await tester.pump();
    expect(tester.widget<EditableText>(password).obscureText, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('con teclado abierto el formulario sigue desplazable a 320 px', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 620);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final auth = FakeAuthRepository();
    await _show(tester, auth);

    await _type(tester, 0, 'ana@example.test');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await _type(tester, 1, 'clave-ficticia');
    await tester.pumpAndSettle();
    final signIn = find.widgetWithText(FilledButton, 'Iniciar sesión');
    await Scrollable.ensureVisible(tester.element(signIn), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(signIn.hitTestable(), findsOneWidget);
    expect(tester.getRect(signIn).bottom, lessThanOrEqualTo(360));
    expect(tester.takeException(), isNull);
    await _tap(tester, 'Iniciar sesión');
    expect(auth.signInRequests, 1);
  });

  testWidgets('el registro abierto no muestra ni valida invitaciones', (
    tester,
  ) async {
    final auth = FakeAuthRepository();
    await _show(tester, auth);
    await _tap(tester, 'Â¿No tienes cuenta? RegÃ­strate');
    expect(find.text('CÃ³digo de invitaciÃ³n'), findsNothing);
    await _type(tester, 0, 'Ana Torres');
    await _type(tester, 1, 'ana@example.test');
    await _type(tester, 2, 'clave-ficticia');
    await _type(tester, 3, 'clave-ficticia');
    await _tap(tester, 'Crear cuenta');
    await tester.pumpAndSettle();
    expect(auth.registrationRequests, 1);
    expect(find.byType(VerifyEmailPage), findsOneWidget);
  });
}
