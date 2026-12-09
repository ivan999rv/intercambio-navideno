import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/auth_failure.dart';
import '../models/auth_user.dart';
import '../models/user_profile.dart';
import '../repositories/auth_repository.dart';
import '../repositories/profile_repository.dart';

enum AuthStage { restoring, signedOut, verification, signedIn, sessionError }

class AuthController extends ChangeNotifier {
  AuthController(this._auth, [this._profiles, this._authorizeRegistration]) {
    unawaited(restoreSession());
  }

  final AuthRepository _auth;
  final ProfileRepository? _profiles;
  final Future<void> Function(String code, String email)?
  _authorizeRegistration;
  bool get requiresInvitation => _authorizeRegistration != null;
  Future<bool> prepareRegistration(String code, String email) => _run(() async {
    await _authorizeRegistration?.call(code, email.trim());
  });
  StreamSubscription<AuthUser?>? _subscription;
  Timer? _resendTimer;
  AuthUser? _user;
  bool _restored = false;
  bool _subscribing = false;
  bool _sessionError = false;
  bool _busy = false;
  bool _registering = false;
  bool _checking = false;
  bool _disposed = false;
  bool _verificationSent = false;
  int _resendSeconds = 0;
  String? _message;
  String? _profileMessage;
  String? _profileUid;
  bool _savingProfile = false;
  Object? _profileAttempt;

  AuthUser? get user => _user;
  bool get busy => _busy;
  bool get verificationSent => _verificationSent;
  int get resendSeconds => _resendSeconds;
  String? get message => _message;
  String? get profileMessage => _profileMessage;
  bool get savingProfile => _savingProfile;

  AuthStage get stage {
    if (_sessionError) return AuthStage.sessionError;
    if (!_restored) return AuthStage.restoring;
    final current = _user;
    if (current == null || _registering) return AuthStage.signedOut;
    return current.emailVerified ? AuthStage.signedIn : AuthStage.verification;
  }

  Future<void> restoreSession() async {
    if (_subscribing || _disposed) return;
    _subscribing = true;
    _restored = false;
    _sessionError = false;
    _emit();
    try {
      await _subscription?.cancel();
      if (_disposed) return;
      try {
        await _auth.completeGoogleRedirect();
      } on AuthFailure catch (error) {
        _message = error.message;
      }
      if (_disposed) return;
      _subscription = _auth.watchSession().listen(
        (user) {
          if (!_checking) _acceptUser(user);
        },
        onError: (Object _) => _sessionFailed(),
        onDone: _sessionFailed,
      );
    } catch (_) {
      _sessionFailed();
    } finally {
      _subscribing = false;
    }
  }

  void _sessionFailed() {
    _sessionError = true;
    _emit();
  }

  Future<bool> signIn(String email, String password) => _run(() async {
    await _auth.signIn(email.trim(), password);
    _acceptUser(_auth.currentUser);
  });

  Future<bool> signInWithGoogle({
    String? emailHint,
    bool allowRedirect = true,
  }) => _run(() async {
    await _auth.signInWithGoogle(
      emailHint: emailHint,
      allowRedirect: allowRedirect,
    );
    _acceptUser(_auth.currentUser);
  });

  Future<bool> register(String name, String email, String password) =>
      _run(() async {
        _registering = true;
        try {
          await _auth.createAccount(email.trim(), password);
          _acceptUser(_auth.currentUser);
          try {
            await _auth.updateDisplayName(name.trim());
          } catch (_) {
            _message = 'La cuenta se creó. El nombre no pudo guardarse.';
          }
          _acceptUser(_auth.currentUser);
          try {
            await _sendVerification();
          } catch (_) {
            _message = 'No se pudo enviar el enlace. Usa Reenviar correo para volver a intentarlo.';
          }
        } finally {
          _registering = false;
        }
      });

  Future<bool> checkVerification() => _run(() async {
    _checking = true;
    try {
      final current = await _auth.refreshSession();
      _acceptUser(current);
      if (current != null && !current.emailVerified) {
        _message = 'El correo sigue pendiente de verificación. Abre el enlace y vuelve a intentarlo.';
      }
    } finally {
      _checking = false;
    }
  });

  Future<bool> resend() async {
    if (_resendSeconds > 0) return false;
    return _run(_sendVerification);
  }

  Future<void> _sendVerification() async {
    await _auth.sendVerification();
    if (_disposed || _user == null) return;
    _verificationSent = true;
    _resendSeconds = 60;
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _resendSeconds--;
      if (_resendSeconds == 0) timer.cancel();
      _emit();
    });
  }

  Future<bool> resetPassword(String email) =>
      _run(() => _auth.requestPasswordReset(email.trim()));

  Future<bool> renameProfile(String name) => _run(() async {
    await _auth.updateDisplayName(name.trim());
    _acceptUser(_auth.currentUser);
    await syncProfile();
  });

  Future<bool> signOut() => _run(() async {
    await _auth.signOut();
    _acceptUser(null);
  });

  void clearMessage() {
    _message = null;
    _emit();
  }

  Future<bool> _run(Future<void> Function() action) async {
    if (_busy || _disposed) return false;
    _busy = true;
    _message = null;
    _emit();
    try {
      await action();
      return true;
    } on AuthFailure catch (error) {
      _message = error.message;
      return false;
    } catch (_) {
      _message = 'No se pudo completar la solicitud. Inténtalo de nuevo.';
      return false;
    } finally {
      _busy = false;
      _emit();
    }
  }

  void _acceptUser(AuthUser? current) {
    if (_disposed) return;
    if (_user?.uid != current?.uid) {
      _message = null;
      _resendTimer?.cancel();
      _resendSeconds = 0;
      _verificationSent = false;
      _profileUid = null;
      _profileMessage = null;
      _savingProfile = false;
      _profileAttempt = null;
    }

    _user = current;
    _restored = true;
    _sessionError = false;
    _emit();

    if (current != null &&
        current.emailVerified &&
        _profileUid != current.uid) {
      unawaited(syncProfile());
    }
  }

  Future<void> syncProfile() async {
    final current = _user;
    final profiles = _profiles;
    if (profiles == null ||
        current == null ||
        !current.emailVerified ||
        current.email.isEmpty ||
        _savingProfile) {
      return;
    }
    final attempt = Object();
    _profileAttempt = attempt;
    _profileUid = current.uid;
    _savingProfile = true;
    _profileMessage = null;
    _emit();
    try {
      await profiles.ensureProfile(UserProfile.fromUser(current));
    } catch (_) {
      if (identical(_profileAttempt, attempt)) {
        _profileMessage =
            'Tu sesión está activa. No se pudo guardar tu perfil.';
      }
    } finally {
      if (identical(_profileAttempt, attempt)) {
        _savingProfile = false;
        _emit();
      }
    }
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    _resendTimer?.cancel();
    super.dispose();
  }
}
