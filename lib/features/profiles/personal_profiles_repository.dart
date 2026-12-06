import 'package:cloud_firestore/cloud_firestore.dart';

import 'personal_details.dart';

abstract interface class PersonalProfilesRepository {
  Future<PersonalDetails> load(String uid, {String? dependentId});
  Future<void> save(String uid, ProfileChanges changes, {String? dependentId});
}

class FirestorePersonalProfilesRepository
    implements PersonalProfilesRepository {
  const FirestorePersonalProfilesRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _details(
    String uid,
    String? dependentId,
  ) {
    final user = _db.collection('users').doc(uid);
    final owner = dependentId == null
        ? user
        : user.collection('dependents').doc(dependentId);
    return owner.collection('personal').doc('gifts');
  }

  @override
  Future<PersonalDetails> load(String uid, {String? dependentId}) async {
    final doc = await _details(
      uid,
      dependentId,
    ).get(const GetOptions(source: Source.server));
    return PersonalDetails.fromMap(doc.data());
  }

  @override
  Future<void> save(
    String uid,
    ProfileChanges changes, {
    String? dependentId,
  }) => _db.runTransaction((transaction) async {
    final reference = _details(uid, dependentId);
    final snapshot = await transaction.get(reference);
    final profile = PersonalDetails.fromMap(snapshot.data()).apply(changes);
    transaction.set(reference, personalDetailsFields(profile));
  });
}

Map<String, Object> personalDetailsFields(PersonalDetails profile) => {
  'values': {
    for (final entry in profile.values.entries) entry.key.name: entry.value,
  },
  'shared': [for (final field in profile.shared) field.name],
  'visibilitySet': [for (final field in profile.visibilitySet) field.name],
  'updatedAt': FieldValue.serverTimestamp(),
};
