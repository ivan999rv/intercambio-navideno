import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/auth_failure.dart';
import '../models/auth_user.dart';
import '../repositories/auth_repository.dart';
import 'google_redirect_stub.dart'
    if (dart.library.js_interop) 'google_redirect_web.dart';

class FirebaseAuthService implements AuthRepository {
  FirebaseAuthService(
    this._auth, {
    required this.useEmulators,
    this.beforeSignOut,
  });

  final FirebaseAuth _auth;
  final bool useEmulators;
  final Future<void> Function()? beforeSignOut;
  static bool _googleInitialized = false;

  @override
  Stream<AuthUser?> watchSession() => _auth.userChanges().map(_mapUser);

  @override
  AuthUser? get currentUser => _mapUser(_auth.currentUser);

  AuthUser? _mapUser(User? user) {
    if (user == null) return null;
    return AuthUser(
      uid: user.uid,
      email: user.email ?? '',
      emailVerified: user.emailVerified,
      displayName: user.displayName,
      photoUrl: user.photoURL,
    );
  }

  User get _signedInUser {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure('La sesión se cerró. Vuelve a iniciar sesión.');
    }
    return user;
  }

  @override
  Future<void> signIn(String email, String password) => _run(
    () => _auth.signInWithEmailAndPassword(email: email, password: password),
  );

  @override
  Future<void> createAccount(String email, String password) => _run(
    () =>
        _auth.createUserWithEmailAndPassword(email: email, password: password),
  );

  @override
  Future<void> updateDisplayName(String name) =>
      _run(() => _signedInUser.updateDisplayName(name));

  @override
  Future<void> sendVerification() =>
      _run(() => _signedInUser.sendEmailVerification());

  @override
  Future<AuthUser?> refreshSession() async {
    try {
      final previous = _auth.currentUser;
      if (previous == null) return null;
      await previous.reload();
      final refreshed = _auth.currentUser;
      if (refreshed?.uid != previous.uid) return _mapUser(refreshed);
      if (refreshed!.emailVerified) await refreshed.getIdToken(true);
      return currentUser;
    } on FirebaseAuthException catch (error) {
      if (error.code == 'user-disabled' ||
          error.code == 'user-not-found' ||
          error.code == 'user-token-expired' ||
          error.code == 'invalid-user-token') {
        await signOut();
        return null;
      }
      throw _failure(error);
    }
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (error) {
      if (error.code != 'user-not-found' && error.code != 'user-disabled') {
        throw _failure(error);
      }
    }
  }

  @override
  Future<void> signInWithGoogle({
    String? emailHint,
    bool allowRedirect = true,
  }) async {
    try {
      if (kIsWeb) {
        final provider = GoogleAuthProvider().setCustomParameters({
          'prompt': 'select_account',
          'login_hint': ?emailHint,
        });
        final url = Uri.base;
        final canRedirect =
            allowRedirect &&
            !useEmulators &&
            url.scheme == 'https' &&
            url.port == 443 &&
            url.host == _auth.app.options.authDomain;
        if (canRedirect &&
            defaultTargetPlatform == TargetPlatform.iOS &&
            markGoogleRedirect()) {
          await _openGoogleRedirect(provider);
          return;
        }
        try {
          // Keep the popup within the original tap.
          await _auth.signInWithPopup(provider);
        } on FirebaseAuthException catch (error) {
          if (error.code != 'popup-blocked' ||
              !canRedirect ||
              !markGoogleRedirect()) {
            rethrow;
          }
          await _openGoogleRedirect(provider);
        }
        return;
      }

      if (useEmulators) {
        throw const AuthFailure(
          'Prueba el acceso simulado con Google desde la versión web.',
        );
      }
      await _auth.signInWithCredential(await nativeGoogleCredential());
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled ||
          error.code == GoogleSignInExceptionCode.interrupted) {
        return;
      }
      if (error.code == GoogleSignInExceptionCode.clientConfigurationError) {
        throw const AuthFailure(
          'El acceso con Google aún requiere configuración en este dispositivo.',
        );
      }
      throw const AuthFailure(
        'No se pudo iniciar sesión con Google. Inténtalo de nuevo.',
      );
    } on FirebaseAuthException catch (error) {
      if (error.code == 'popup-closed-by-user' ||
          error.code == 'cancelled-popup-request') {
        return;
      }
      throw _failure(error);
    }
  }

  Future<void> _openGoogleRedirect(GoogleAuthProvider provider) async {
    try {
      await _auth.signInWithRedirect(provider);
    } catch (_) {
      clearGoogleRedirect();
      rethrow;
    }
  }

  @override
  Future<void> completeGoogleRedirect() async {
    if (!kIsWeb || !hasGoogleRedirect()) return;
    try {
      await _auth.getRedirectResult();
    } on FirebaseAuthException catch (error) {
      if (error.code != 'no-auth-event') throw _failure(error);
    } finally {
      clearGoogleRedirect();
    }
  }

  static Future<OAuthCredential> nativeGoogleCredential() async {
    final google = GoogleSignIn.instance;
    if (!_googleInitialized) {
      await google.initialize();
      _googleInitialized = true;
    }
    final account = await google.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const AuthFailure('Google no pudo completar el acceso.');
    }
    return GoogleAuthProvider.credential(idToken: idToken);
  }

  @override
  Future<void> signOut() async {
    await beforeSignOut?.call();
    await _run(_auth.signOut);
    if (_googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } on GoogleSignInException {
        // Firebase has already closed the Tocó session.
      }
    }
  }

  Future<void> _run(Future<void> Function() operation) async {
    try {
      await operation();
    } on FirebaseAuthException catch (error) {
      throw _failure(error);
    }
  }

  AuthFailure _failure(FirebaseAuthException error) {
    if (const {
      'internal-error',
      'blocking-function-error',
      'invalid-credential',
    }.contains(error.code)) {
      final message = error.message ?? '';
      const registrationMessages = [
        'Necesitas una invitación válida para registrarte.',
        'Esta invitación fue revocada.',
        'Esta invitación ya venció.',
        'Esta invitación ya se utilizó.',
        'Tocó alcanzó su límite de cuentas.',
        'Los nuevos registros están temporalmente suspendidos.',
      ];
      for (final allowed in registrationMessages) {
        if (message.contains(allowed)) return AuthFailure(allowed);
      }
    }
    return AuthFailure(switch (error.code) {
      'invalid-credential' || 'wrong-password' || 'user-not-found' =>
        'Revisa el correo y la contraseña e inténtalo de nuevo.',
      'email-already-in-use' => 'No se pudo crear esta cuenta. Intenta iniciar sesión o recuperar tu contraseña.',
      'weak-password' || 'password-does-not-meet-requirements' =>
        'La contraseña no cumple los requisitos. Elige otra.',
      'invalid-email' => 'Introduce un correo electrónico válido.',
      'network-request-failed' => 'Revisa tu conexión e inténtalo de nuevo.',
      'too-many-requests' =>
        'Espera unos minutos antes de volver a intentarlo.',
      'account-exists-with-different-credential' ||
      'credential-already-in-use' => 'Usa el método con el que registraste tu cuenta. Si usaste correo y contraseña, puedes recuperar tu contraseña.',
      'popup-blocked' => 'Permite ventanas emergentes para Tocó y vuelve a tocar el botón de Google. También puedes usar correo y contraseña.',
      'unauthorized-domain' ||
      'operation-not-allowed' ||
      'configuration-not-found' => 'Este método de acceso aún requiere configuración. Prueba otro método o inténtalo más tarde.',
      'user-disabled' =>
        'No se pudo acceder a la cuenta. Contacta con soporte.',
      _ => 'No se pudo completar la solicitud. Inténtalo de nuevo.',
    });
  }
}
