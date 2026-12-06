import 'package:cloud_firestore/cloud_firestore.dart';

import '../../groups/repositories/workspace_repository.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/personal_profiles_repository.dart';
import '../models/dependent_profile.dart';
import 'dependents_repository.dart';

class FirestoreDependentsRepository
    implements DependentsRepository, LiveDependentsRepository {
  const FirestoreDependentsRepository(this._db);

  final FirebaseFirestore _db;
  static const _server = GetOptions(source: Source.server);

  CollectionReference<Map<String, dynamic>> _dependents(String uid) =>
      _db.collection('users').doc(uid).collection('dependents');

  CollectionReference<Map<String, dynamic>> _directory(String groupId) =>
      _db.collection('groups').doc(groupId).collection('linkedParticipants');

  DocumentReference<Map<String, dynamic>> _link(
    String groupId,
    String uid,
    String id,
  ) => _directory(groupId).doc('${uid}_$id');

  DocumentReference<Map<String, dynamic>> _member(String groupId, String uid) =>
      _db.collection('groups').doc(groupId).collection('members').doc(uid);

  DocumentReference<Map<String, dynamic>> _publication(
    DocumentReference<Map<String, dynamic>> link,
  ) => link.collection('details').doc('profile');

  Future<QuerySnapshot<Map<String, dynamic>>> _memberships(String uid) =>
      _db.collection('users').doc(uid).collection('memberships').get(_server);

  List<DependentProfile> _profiles(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) => [
    for (final doc in snapshot.docs)
      DependentProfile(
        id: doc.id,
        displayName: doc['displayName'] as String,
        age: doc.data()['age'] as int?,
        active: doc['active'] as bool,
      ),
  ];

  @override
  Future<List<DependentProfile>> listDependents(String uid) async =>
      _profiles(await _dependents(uid).orderBy('displayName').get(_server));

  @override
  Stream<List<DependentProfile>> watchDependents(String uid) =>
      _dependents(uid).orderBy('displayName').snapshots().map(_profiles);

  @override
  Future<void> createDependent(
    String uid,
    String name,
    int? age, {
    bool? shareAge,
  }) async {
    final profile = _dependents(uid).doc();
    final batch = _db.batch();
    batch.set(profile, {
      'displayName': name.trim(),
      'age': ?age,
      'guardianUid': uid,
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (age != null || shareAge != null) {
      final privacy = const PersonalDetails().applyDependentAge(
        previous: null,
        age: age,
        share: shareAge,
      );
      batch.set(
        profile.collection('personal').doc('gifts'),
        personalDetailsFields(privacy),
      );
    }
    await batch.commit();
  }

  @override
  Future<PersonalDetails> loadDependentDetails(String uid, String id) =>
      FirestorePersonalProfilesRepository(_db).load(uid, dependentId: id);

  @override
  Future<bool> editDependent(
    String uid,
    DependentProfile original,
    String name,
    int? age, {
    required ProfileChanges changes,
  }) async {
    final profile = _dependents(uid).doc(original.id);
    final trimmed = name.trim();
    final renamed = await _db.runTransaction((transaction) async {
      final previous = await transaction.get(profile);
      if (!previous.exists || previous['active'] != true) {
        throw const WorkspaceFailure('Este perfil está desactivado.');
      }
      final previousAge = previous.data()?['age'] as int?;
      final previousName = previous['displayName'] as String;
      final nextAge = age == original.age ? previousAge : age;
      final nextName = trimmed == original.displayName.trim()
          ? previousName
          : trimmed;
      if (previousAge != nextAge ||
          changes.values.isNotEmpty ||
          changes.visibility.isNotEmpty) {
        final preferences = profile.collection('personal').doc('gifts');
        final details =
            PersonalDetails.fromMap((await transaction.get(preferences)).data())
                .applyDependentChanges(
                  changes,
                  previousAge: previousAge,
                  age: nextAge,
                );
        transaction.set(preferences, personalDetailsFields(details));
      }
      if (previousName != nextName || previousAge != nextAge) {
        transaction.update(profile, {
          'displayName': nextName,
          'age': nextAge ?? FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      return previousName != nextName;
    });
    if (!renamed) return true;
    try {
      await synchronizeDependent(uid, original.id);
      return true;
    } on FirebaseException {
      return false;
    }
  }

  @override
  Future<void> deactivateDependent(String uid, String id) =>
      _db.runTransaction((transaction) async {
        final profile = _dependents(uid).doc(id);
        final current = await transaction.get(profile);
        if (!current.exists || current['active'] != true) return;
        transaction.update(profile, {
          'active': false,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

  @override
  Future<Set<String>> linkedGroups(String uid, String id) async {
    final memberships = await _memberships(uid);
    final results = await Future.wait(
      memberships.docs.map((membership) async {
        final link = await _link(membership.id, uid, id).get(_server);
        return link.exists &&
                link['membershipJoinedAt'] == membership['joinedAt']
            ? membership.id
            : null;
      }),
    );
    return results.nonNulls.toSet();
  }

  @override
  Future<void> linkDependent(String uid, String id, String groupId) =>
      Future.error(
        const WorkspaceFailure(
          'Abre Solicitudes de incorporación para vincular este perfil.',
        ),
      );

  @override
  Future<void> synchronizeDependent(String uid, String id) async {
    final groups = await linkedGroups(uid, id);
    await Future.wait(
      groups.map((groupId) => _synchronizeName(groupId, uid, id)),
    );
  }

  Future<void> _synchronizeName(String groupId, String uid, String id) =>
      _db.runTransaction((transaction) async {
        final member = await transaction.get(_member(groupId, uid));
        if (!member.exists) return;
        final reference = _link(groupId, uid, id);
        final link = await transaction.get(reference);
        if (!link.exists || link['membershipJoinedAt'] != member['joinedAt']) {
          return;
        }
        final dependent = await transaction.get(_dependents(uid).doc(id));
        if (!dependent.exists || dependent['active'] != true) return;
        transaction.set(_publication(reference), {
          'displayName': dependent['displayName'],
          'linkedAt': link['linkedAt'],
        });
      });

  @override
  Future<List<LinkedParticipant>> listGroupParticipants(String groupId) async {
    final directory = await _directory(groupId).get(_server);
    final profiles = await Future.wait(
      directory.docs.map((link) async {
        try {
          final name = await _publication(link.reference).get(_server);
          if (!name.exists) return null;
          return LinkedParticipant(
            id: link.id,
            dependentId: link['dependentId'] as String,
            guardianUid: link['guardianUid'] as String,
            displayName: name['displayName'] as String,
            linkedAt: (link['linkedAt'] as Timestamp).toDate(),
          );
        } on FirebaseException catch (error) {
          // Rules intentionally hide inactive, stale and former-membership names.
          if (error.code == 'permission-denied') return null;
          rethrow;
        }
      }),
    );
    return profiles.nonNulls.toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
  }
}
