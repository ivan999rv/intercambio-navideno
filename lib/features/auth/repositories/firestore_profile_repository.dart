import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/user_profile.dart';
import 'profile_repository.dart';

class FirestoreProfileRepository implements ProfileRepository {
  const FirestoreProfileRepository(this._firestore);

  final FirebaseFirestore _firestore;

  @override
  Future<void> ensureProfile(UserProfile profile) async {
    final document = _firestore.collection('users').doc(profile.uid);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(document);
      final current = snapshot.data();
      final fields = {
        'uid': profile.uid,
        'displayName': profile.displayName,
        'email': profile.email,
        if (profile.photoUrl != null) 'photoUrl': profile.photoUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (current == null) {
        transaction.set(document, {
          ...fields,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else if (current['displayName'] != profile.displayName ||
          current['email'] != profile.email ||
          current['photoUrl'] != profile.photoUrl) {
        transaction.update(document, {
          ...fields,
          if (profile.photoUrl == null && current.containsKey('photoUrl'))
            'photoUrl': FieldValue.delete(),
        });
      }
    });
  }
}
