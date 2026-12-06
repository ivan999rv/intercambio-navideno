import 'package:cloud_firestore/cloud_firestore.dart';

import '../../dependents/repositories/dependents_repository.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../models/draw_restriction.dart';
import '../models/exchange_participation.dart';
import '../services/restriction_mutation.dart';
import 'exchange_participation_repository.dart';

typedef _Candidate = ({ExchangeParticipant person, Timestamp sourceAt});

class FirestoreExchangeParticipationRepository
    implements ExchangeParticipationRepository {
  const FirestoreExchangeParticipationRepository(this._db, this._dependents);

  final FirebaseFirestore _db;
  final DependentsRepository _dependents;
  static const _server = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> _group(String id) =>
      _db.collection('groups').doc(id);

  CollectionReference<Map<String, dynamic>> _registrations(
    String groupId,
    String exchangeId,
  ) =>
      _group(groupId)
          .collection('exchanges')
          .doc(exchangeId)
          .collection('participants');

  CollectionReference<Map<String, dynamic>> _restrictions(
    String groupId,
    String exchangeId,
  ) =>
      _group(groupId)
          .collection('exchanges')
          .doc(exchangeId)
          .collection('restrictions');

  Future<Map<String, _Candidate>> _eligible(String groupId) async {
    final (members, dependents) = await (
      _group(groupId).collection('members').get(_server),
      _dependents.listGroupParticipants(groupId),
    ).wait;
    final memberNames = {
      for (final doc in members.docs) doc.id: doc['displayName'] as String,
    };
    final people =
        [
          for (final doc in members.docs)
            (
              person: ExchangeParticipant(
                sourceId: doc.id,
                ownerUid: doc.id,
                displayName: doc['displayName'] as String,
                kind: ExchangeParticipantKind.account,
              ),
              sourceAt: doc['joinedAt'] as Timestamp,
            ),
          for (final person in dependents)
            (
              person: ExchangeParticipant(
                sourceId: person.id,
                ownerUid: person.guardianUid,
                displayName: person.displayName,
                kind: ExchangeParticipantKind.linked,
                guardianName: memberNames[person.guardianUid],
              ),
              sourceAt: Timestamp.fromDate(person.linkedAt),
            ),
        ]..sort(
          (a, b) => a.person.displayName.toLowerCase().compareTo(
            b.person.displayName.toLowerCase(),
          ),
        );
    return {for (final person in people) person.person.id: person};
  }

  @override
  Future<ExchangeRoster> loadRoster(String groupId, String exchangeId) async {
    final (eligible, saved) = await (
      _eligible(groupId),
      _registrations(groupId, exchangeId).get(_server),
    ).wait;
    final current = saved.docs.where(
      (doc) => eligible[doc.id]?.sourceAt == doc['sourceAt'],
    );
    final versions = <String, String>{};
    for (final doc in current) {
      final stamp = doc['registeredAt'] as Timestamp;
      versions[doc.id] = '${stamp.seconds}:${stamp.nanoseconds}';
    }
    return ExchangeRoster(
      eligible.values.map((item) => item.person).toList(),
      versions.keys.toSet(),
      registrationVersions: versions,
    );
  }

  @override
  Future<Set<DrawRestriction>> listRestrictions(
    String groupId,
    String exchangeId,
  ) => _readRestrictions(groupId, exchangeId);

  Future<Set<DrawRestriction>> _readRestrictions(
    String groupId,
    String exchangeId, {
    bool committedOnly = false,
  }) async {
    final result = await _restrictions(groupId, exchangeId).get(_server);
    if (committedOnly &&
        (result.metadata.hasPendingWrites || result.metadata.isFromCache)) {
      throw const WorkspaceFailure('La lista aún tiene cambios pendientes.');
    }
    return {
      for (final doc in result.docs)
        (
          giverId: doc['giverId'] as String,
          recipientId: doc['recipientId'] as String,
        ),
    };
  }

  @override
  Future<void> addRestrictions(
    String groupId,
    String exchangeId,
    Set<DrawRestriction> restrictions,
  ) => replaceRestrictions(groupId, exchangeId, remove: {}, add: restrictions);

  @override
  Future<void> replaceRestrictions(
    String groupId,
    String exchangeId, {
    required Set<DrawRestriction> remove,
    required Set<DrawRestriction> add,
  }) async {
    final collection = _restrictions(groupId, exchangeId);
    final removed = remove.difference(add);
    final added = add.difference(remove);
    if (removed.isEmpty && added.isEmpty) return;
    var prepared = false;
    await completeRestrictionMutation(
      added: added,
      removed: removed,
      writesWerePrepared: () => prepared,
      loadCommitted: () =>
          _readRestrictions(groupId, exchangeId, committedOnly: true),
      mutate: () async {
        await _db.runTransaction<bool>((tx) async {
          final found = await Future.wait([
            for (final edge in {...removed, ...added})
              tx.get(collection.doc(edge.documentId)),
          ]);
          final existing = found
              .where((doc) => doc.exists)
              .map((doc) => doc.id)
              .toSet();
          if (added.every((edge) => existing.contains(edge.documentId)) &&
              !removed.any((edge) => existing.contains(edge.documentId))) {
            return true; // The requested state already exists.
          }
          if (!removed.every((edge) => existing.contains(edge.documentId)) ||
              added.any((edge) => existing.contains(edge.documentId))) {
            throw const WorkspaceFailure(
              'Las restricciones cambiaron. Revisa la lista e inténtalo de nuevo.',
            );
          }
          for (final edge in removed) {
            tx.delete(collection.doc(edge.documentId));
          }
          for (final edge in added) {
            tx.set(collection.doc(edge.documentId), {
              'giverId': edge.giverId,
              'recipientId': edge.recipientId,
              'createdAt': FieldValue.serverTimestamp(),
            });
          }
          prepared = true;
          return true;
        });
      },
    );
  }

  @override
  Future<void> removeRestriction(
    String groupId,
    String exchangeId,
    DrawRestriction restriction,
  ) => _restrictions(groupId, exchangeId).doc(restriction.documentId).delete();

  @override
  Future<void> saveSelection(
    String groupId,
    String exchangeId, {
    required Set<String> add,
    required Set<String> remove,
  }) async {
    final eligible = add.isEmpty
        ? <String, _Candidate>{}
        : await _eligible(groupId);
    if (!add.every(eligible.containsKey)) {
      throw const WorkspaceFailure(
        'Cambió la lista de personas disponibles. Revisa la selección.',
      );
    }
    final registrations = _registrations(groupId, exchangeId);
    // Firestore rules enforce eligibility at commit. Individual writes keep
    // each authorization below the rules lookup limit when selecting all.
    for (final id in add) {
      final candidate = eligible[id]!;
      final reference = registrations.doc(id);
      await _db.runTransaction((tx) async {
        final saved = await tx.get(reference);
        if (saved.data()?['sourceAt'] == candidate.sourceAt) return;
        tx.set(reference, {
          'kind': candidate.person.kind.name,
          'sourceId': candidate.person.sourceId,
          'ownerUid': candidate.person.ownerUid,
          'sourceAt': candidate.sourceAt,
          'registeredAt': FieldValue.serverTimestamp(),
        });
      });
    }
    for (final id in remove) {
      await registrations.doc(id).delete();
    }
  }

  @override
  Future<GiftPreferences> loadPreferences(
    String groupId,
    String exchangeId,
    String participantId,
  ) async {
    final entry = _registrations(groupId, exchangeId).doc(participantId);
    final (registration, document) = await (
      entry.get(_server),
      entry.collection('private').doc('preferences').get(_server),
    ).wait;
    final data = document.data();
    if (!registration.exists ||
        data == null ||
        data['registeredAt'] != registration['registeredAt']) {
      return GiftPreferences(
        version: registration.exists
            ? _preferenceVersion(registration['registeredAt'], null)
            : null,
      );
    }
    return GiftPreferences.fromMap(
      data,
      version: _preferenceVersion(registration['registeredAt'], data),
    );
  }

  String _preferenceVersion(
    Timestamp registeredAt,
    Map<String, dynamic>? data,
  ) {
    final updatedAt = data?['updatedAt'] as Timestamp?;
    return '${registeredAt.seconds}:${registeredAt.nanoseconds}:${updatedAt?.seconds}:${updatedAt?.nanoseconds}';
  }

  @override
  Future<void> savePreferences(
    String groupId,
    String exchangeId,
    String participantId,
    GiftPreferences preferences,
  ) => _db.runTransaction((tx) async {
    final entry = _registrations(groupId, exchangeId).doc(participantId);
    final registration = await tx.get(entry);
    if (!registration.exists) {
      throw const WorkspaceFailure(
        'Esta persona ya no está registrada en el intercambio.',
      );
    }
    final reference = entry.collection('private').doc('preferences');
    final previous = (await tx.get(reference)).data();
    final registeredAt = registration['registeredAt'] as Timestamp;
    final current = previous?['registeredAt'] == registeredAt ? previous : null;
    if (_preferenceVersion(registeredAt, current) != preferences.version) {
      throw const WorkspaceFailure(
        'Las preferencias cambiaron. Vuelve a abrirlas antes de guardar.',
      );
    }
    tx.set(reference, {
      for (final field in GiftField.values)
        if (preferences.value(field) case final String value)
          field.name: current?[field.name] == value ? value : value.trim(),
      'shared': [
        for (final field in preferences.shared)
          if (preferences.value(field) != null) field.name,
      ],
      'registeredAt': registration['registeredAt'],
      'updatedAt': FieldValue.serverTimestamp(),
    });
  });
}
