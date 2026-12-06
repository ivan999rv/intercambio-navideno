import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../features/groups/repositories/workspace_repository.dart';

Future<Map> callWorkspace(
  FirebaseFunctions functions,
  FirebaseAuth auth,
  String name,
  Map<String, Object> payload, {
  Duration timeout = const Duration(seconds: 90),
}) async {
  final user = auth.currentUser;
  if (user == null) {
    throw const WorkspaceFailure(
      'Inicia sesión para continuar.',
      code: 'unauthenticated',
    );
  }
  void checkSession() {
    if (auth.currentUser?.uid != user.uid) {
      throw const WorkspaceFailure(
        'La sesión cambió. Vuelve a abrir esta pantalla.',
        code: 'unauthenticated',
      );
    }
  }

  final callable = functions.httpsCallable(
    name,
    options: HttpsCallableOptions(timeout: timeout),
  );
  for (var attempt = 0; ; attempt++) {
    checkSession();
    try {
      final result = await callable.call<Object?>(payload);
      checkSession();
      return result.data as Map;
    } on FirebaseFunctionsException catch (error) {
      final details = error.details;
      final reason = details is Map ? details['reason'] as String? : null;
      // Callable rejects these credentials before executing any mutation.
      if (attempt == 0 &&
          (reason == 'email-unverified' ||
              reason == 'token-stale' ||
              (error.code == 'unauthenticated' && reason == null))) {
        try {
          checkSession();
          await user.getIdToken(true);
          continue;
        } on FirebaseAuthException catch (refresh) {
          if (refresh.code == 'network-request-failed') {
            throw const WorkspaceFailure(
              'No pudimos renovar la sesión. Revisa tu conexión.',
              code: 'unavailable',
            );
          }
          throw const WorkspaceFailure(
            'Tu sesión terminó. Inicia sesión de nuevo.',
            code: 'unauthenticated',
          );
        }
      }
      throw WorkspaceFailure(
        switch (error.code) {
          'unauthenticated' =>
            'Tu sesión terminó o ya no es válida. Inicia sesión de nuevo.',
          'unavailable' || 'deadline-exceeded' =>
            'No pudimos comunicarnos con Tocó. Revisa tu conexión.',
          'internal' =>
            'No se pudo completar la operación. Inténtalo de nuevo.',
          'permission-denied' =>
            error.message ?? 'Tu cuenta no tiene permiso para esta acción.',
          _ => error.message ?? 'No se pudo completar la operación.',
        },
        code: error.code,
        reason: reason,
      );
    }
  }
}
