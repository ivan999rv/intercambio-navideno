import 'package:cloud_firestore/cloud_firestore.dart';

import '../../groups/repositories/workspace_repository.dart';
import '../models/draw_restriction.dart';

/// A committed write can outlive a timed-out transport response. A server read
/// verifies the intended directions without issuing the write a second time.
Future<void> completeRestrictionMutation({
  required Future<void> Function() mutate,
  required Future<Set<DrawRestriction>> Function() loadCommitted,
  required bool Function() writesWerePrepared,
  required Set<DrawRestriction> added,
  required Set<DrawRestriction> removed,
}) async {
  try {
    await mutate();
    return;
  } on WorkspaceFailure {
    rethrow;
  } catch (error) {
    if (error is FirebaseException) {
      final denied = switch (error.code) {
        'permission-denied' || 'unauthenticated' => 'No tienes permiso para cambiar las restricciones de este intercambio.',
        'failed-precondition' ||
        'aborted' ||
        'invalid-argument' ||
        'not-found' => 'La configuración cambió. Actualiza las restricciones antes de volver a intentar.',
        _ => null,
      };
      if (denied != null) throw WorkspaceFailure(denied, code: error.code);
    }
    if (!writesWerePrepared()) {
      throw const WorkspaceFailure(
        'No se pudo iniciar el cambio. Revisa tu conexión y vuelve a intentarlo.',
      );
    }
  }

  try {
    final committed = await loadCommitted().timeout(const Duration(seconds: 7));
    if (committed.containsAll(added) && !removed.any(committed.contains)) {
      return;
    }
  } on Object {
    // A failed reconciliation leaves the last confirmed list intact.
  }

  throw const WorkspaceFailure(
    'Aún no pudimos confirmar el cambio. Actualiza las restricciones antes de repetirlo.',
    reason: 'restriction-outcome-unknown',
  );
}
