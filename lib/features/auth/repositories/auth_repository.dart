import '../models/auth_user.dart';

abstract interface class AuthRepository {
  Stream<AuthUser?> watchSession();
  AuthUser? get currentUser;

  Future<void> signIn(String email, String password);
  Future<void> createAccount(String email, String password);
  Future<void> updateDisplayName(String name);
  Future<void> signInWithGoogle({String? emailHint, bool allowRedirect = true});
  Future<void> completeGoogleRedirect();
  Future<void> sendVerification();
  Future<AuthUser?> refreshSession();
  Future<void> requestPasswordReset(String email);
  Future<void> signOut();
}
