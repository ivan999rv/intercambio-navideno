import 'dart:async';

import 'package:intercambio_navideno/features/auth/models/auth_failure.dart';
import 'package:intercambio_navideno/features/auth/models/auth_user.dart';
import 'package:intercambio_navideno/features/auth/repositories/auth_repository.dart';

const verifiedUser = AuthUser(
  uid: 'cuenta-1',
  email: 'ana@example.test',
  emailVerified: true,
  displayName: 'Ana Torres',
);

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({AuthUser? initialUser}) : _user = initialUser;

  final _changes = StreamController<AuthUser?>.broadcast();
  AuthUser? _user;
  Completer<void>? restoration;
  Completer<void>? signInGate;
  bool failsSignIn = false;
  bool failsRegistration = false;
  bool failsVerificationSend = false;
  bool verifiedOnRefresh = false;
  int signInRequests = 0;
  int registrationRequests = 0;
  int googleRequests = 0;
  int verificationRequests = 0;
  int signOutRequests = 0;
  String? resetEmail;

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> watchSession() async* {
    final gate = restoration;
    if (gate != null) await gate.future;
    yield _user;
    yield* _changes.stream;
  }

  void _setUser(AuthUser? user) {
    _user = user;
    _changes.add(user);
  }

  @override
  Future<void> signIn(String email, String password) async {
    signInRequests++;
    final gate = signInGate;
    if (gate != null) await gate.future;
    if (failsSignIn) throw const AuthFailure('Revisa tus datos.');
    _setUser(verifiedUser);
  }

  @override
  Future<void> createAccount(String email, String password) async {
    registrationRequests++;
    if (failsRegistration) {
      throw const AuthFailure('No se pudo crear esta cuenta.');
    }
    _setUser(
      AuthUser(uid: verifiedUser.uid, email: email, emailVerified: false),
    );
  }

  @override
  Future<void> updateDisplayName(String name) async {
    final user = _user!;
    _setUser(
      AuthUser(
        uid: user.uid,
        email: user.email,
        emailVerified: user.emailVerified,
        displayName: name,
      ),
    );
  }

  @override
  Future<void> signInWithGoogle() async {
    googleRequests++;
    // A dismissed provider flow leaves the native session unchanged.
  }

  @override
  Future<void> sendVerification() async {
    verificationRequests++;
    if (failsVerificationSend) throw const AuthFailure('No se pudo enviar.');
  }

  @override
  Future<AuthUser?> refreshSession() async {
    if (verifiedOnRefresh) _setUser(verifiedUser);
    return _user;
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    resetEmail = email;
  }

  @override
  Future<void> signOut() async {
    signOutRequests++;
    _setUser(null);
  }
}
