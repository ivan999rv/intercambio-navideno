import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../auth/models/auth_failure.dart';
import '../../auth/services/firebase_auth_service.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../../profiles/personal_details.dart';
import '../models/draw_result.dart';
import '../models/exchange_participation.dart';
import 'draw_results_repository.dart';

class FunctionsDrawResultsRepository implements DrawResultsRepository {
  const FunctionsDrawResultsRepository(
    this._functions,
    this._auth, {
    required this.useEmulators,
  });

  final FirebaseFunctions _functions;
  final FirebaseAuth _auth;
  final bool useEmulators;
  static const _device = MethodChannel('com.toco.intercambios/draw_protection');

  User get _user {
    final user = _auth.currentUser;
    if (user == null || !user.emailVerified) {
      throw const WorkspaceFailure('Inicia sesión con una cuenta verificada.');
    }
    return user;
  }

  void _sameSession(String uid) {
    if (_auth.currentUser?.uid != uid) {
      throw const WorkspaceFailure(
        'La sesión cambió. Vuelve a abrir el intercambio.',
      );
    }
  }

  Future<Map> _call(
    String name,
    String groupId,
    String exchangeId, [
    Map<String, Object> extra = const {},
  ]) async {
    final uid = _user.uid;
    try {
      final result = await _functions
          .httpsCallable(
            name,
            options: HttpsCallableOptions(timeout: const Duration(seconds: 90)),
          )
          .call<Object?>({
            'groupId': groupId,
            'exchangeId': exchangeId,
            ...extra,
          });
      _sameSession(uid);
      return result.data as Map;
    } on FirebaseFunctionsException catch (error) {
      throw WorkspaceFailure(switch (error.code) {
        'unavailable' || 'deadline-exceeded' => 'No se pudo contactar al servicio de sorteo. Actualiza el intercambio e inténtalo de nuevo.',
        'internal' => 'El servicio no pudo completar la operación.',
        _ => error.message ?? 'El servicio no autorizó la operación.',
      });
    }
  }

  @override
  Future<void> finalize(String groupId, String exchangeId) async {
    final data = await _call('finalizeDraw', groupId, exchangeId);
    if (data['status'] != 'drawn') {
      throw const WorkspaceFailure('El servicio no confirmó el sorteo.');
    }
  }

  @override
  Future<List<DrawGiver>> myGifts(String groupId, String exchangeId) async {
    final data = await _call('getMyDrawGifts', groupId, exchangeId);
    return (data['gifts'] as List)
        .cast<Map>()
        .map((row) => (id: row['id'] as String, name: row['name'] as String))
        .toList();
  }

  @override
  Future<PersonalDrawResult> personalResult(
    String groupId,
    String exchangeId,
    String giverId, {
    bool includeProfile = false,
  }) async {
    final data = await _call('getMyDrawResult', groupId, exchangeId, {
      'giverId': giverId,
      if (includeProfile) 'includeProfile': true,
    });
    final notes = data['notes'] as Map?;
    return PersonalDrawResult(
      recipientName: data['recipientName'] as String,
      deliveryDate: DateTime.fromMillisecondsSinceEpoch(
        (data['deliveryDate'] as num).toInt(),
        isUtc: true,
      ),
      budgetCents: (data['budgetCents'] as num?)?.toInt(),
      notes: notes == null ? null : GiftPreferences.fromMap(notes),
      profile: data['profile'] is Map
          ? PersonalDetails.fromMap({'values': data['profile']})
          : null,
    );
  }

  @override
  Future<List<DrawGiver>> givers(String groupId, String exchangeId) async {
    final data = await _call('getDrawGivers', groupId, exchangeId);
    return (data['givers'] as List)
        .cast<Map>()
        .map((row) => (id: row['id'] as String, name: row['name'] as String))
        .toList();
  }

  @override
  Future<List<RevealedAssignment>> reveal(
    String groupId,
    String exchangeId, {
    required String giverId,
  }) async {
    final data = await _call('revealDraw', groupId, exchangeId, {
      'scope': 'individual',
      'giverId': giverId,
    });
    return (data['assignments'] as List)
        .cast<Map>()
        .map(
          (row) => (
            giverName: row['giverName'] as String,
            recipientName: row['recipientName'] as String,
          ),
        )
        .toList();
  }

  @override
  Set<DrawReauthMethod> get reauthMethods => {
    for (final provider in _auth.currentUser?.providerData ?? <UserInfo>[])
      if (provider.providerId == 'password')
        DrawReauthMethod.password
      else if (provider.providerId == 'google.com')
        DrawReauthMethod.google,
  };

  @override
  Future<bool> confirmOnDevice() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    final decision = await _device.invokeMethod<String>('confirmReveal');
    return decision == 'confirmed' || decision == 'unavailable';
  }

  @override
  Future<void> reauthenticate(
    DrawReauthMethod method, {
    String? password,
  }) async {
    final user = _user;
    try {
      switch (method) {
        case DrawReauthMethod.password:
          if (user.email == null || password == null || password.isEmpty) {
            throw const WorkspaceFailure(
              'Introduce la contraseña de tu cuenta.',
            );
          }
          await user.reauthenticateWithCredential(
            EmailAuthProvider.credential(
              email: user.email!,
              password: password,
            ),
          );
        case DrawReauthMethod.google:
          final provider = GoogleAuthProvider().setCustomParameters({
            'prompt': 'select_account',
          });
          if (kIsWeb) {
            await user.reauthenticateWithPopup(provider);
          } else {
            if (useEmulators) {
              throw const WorkspaceFailure(
                'Para confirmar una cuenta simulada de Google, abre Tocó en la web.',
              );
            }
            await user.reauthenticateWithCredential(
              await FirebaseAuthService.nativeGoogleCredential(),
            );
          }
      }
      _sameSession(user.uid);
      await user.getIdToken(true);
      _sameSession(user.uid);
    } on AuthFailure catch (error) {
      throw WorkspaceFailure(error.message);
    } on GoogleSignInException catch (error) {
      throw WorkspaceFailure(switch (error.code) {
        GoogleSignInExceptionCode.canceled ||
        GoogleSignInExceptionCode.interrupted => 'La confirmación se canceló.',
        _ => 'Google no pudo confirmar tu cuenta. Inténtalo de nuevo.',
      });
    } on FirebaseAuthException catch (error) {
      throw WorkspaceFailure(switch (error.code) {
        'popup-blocked' =>
          'Permite la ventana de Google para confirmar tu cuenta.',
        'popup-closed-by-user' ||
        'cancelled-popup-request' => 'La confirmación se canceló.',
        'user-mismatch' =>
          'Confirma la misma cuenta con la que iniciaste sesión.',
        _ => 'No se pudo confirmar la identidad. Revisa tus datos e inténtalo de nuevo.',
      });
    }
  }
}
