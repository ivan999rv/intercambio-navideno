import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/features/exchanges/models/draw_restriction.dart';
import 'package:intercambio_navideno/features/exchanges/services/restriction_mutation.dart';
import 'package:intercambio_navideno/features/groups/repositories/workspace_repository.dart';

const first = (giverId: 'account_a', recipientId: 'account_b');
const reverse = (giverId: 'account_b', recipientId: 'account_a');

void main() {
  test('una escritura confirmada no necesita reconciliación', () async {
    await completeRestrictionMutation(
      mutate: () async {},
      loadCommitted: () => throw StateError('No debe consultar'),
      writesWerePrepared: () => true,
      added: {first},
      removed: {},
    );
  });

  test('agregar y eliminar en ambos sentidos se confirma aunque se pierda la respuesta', () async {
    final persisted = <DrawRestriction>{};
    var executions = 0;
    for (final adding in [true, false]) {
      await completeRestrictionMutation(
        mutate: () async {
          executions++;
          if (adding) {
            persisted.addAll({first, reverse});
          } else {
            persisted.clear();
          }
          throw TimeoutException(
            'Se perdió la confirmación después del commit',
          );
        },
        loadCommitted: () async => persisted,
        writesWerePrepared: () => true,
        added: adding ? {first, reverse} : {},
        removed: adding ? {} : {first, reverse},
      );
    }
    expect(executions, 2);
    expect(persisted, isEmpty);
  });

  test(
    'una denegación real no se convierte en éxito y no ejecuta otra consulta',
    () async {
      await expectLater(
        completeRestrictionMutation(
          mutate: () async => throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
          loadCommitted: () => throw StateError('No debe consultar'),
          writesWerePrepared: () => true,
          added: {first},
          removed: {},
        ),
        throwsA(
          isA<WorkspaceFailure>().having(
            (e) => e.code,
            'código',
            'permission-denied',
          ),
        ),
      );
    },
  );

  test(
    'un estado diferente al esperado queda pendiente de confirmación',
    () async {
      await expectLater(
        completeRestrictionMutation(
          mutate: () async => throw TimeoutException('No hay confirmación'),
          loadCommitted: () async => {first},
          writesWerePrepared: () => true,
          added: {first, reverse},
          removed: {},
        ),
        throwsA(
          isA<WorkspaceFailure>().having(
            (e) => e.reason,
            'motivo',
            'restriction-outcome-unknown',
          ),
        ),
      );
    },
  );
}
