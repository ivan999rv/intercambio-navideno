import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/services/workspace_callable.dart';

abstract interface class PlatformWorkspace {
  PlatformRepository get platform;
}

class CreationAccess {
  const CreationAccess({
    this.mode = 'none',
    this.status,
    this.reason,
    this.retryAt,
  });

  final String mode;
  final String? status, reason;
  final DateTime? retryAt;

  bool get authorized => mode == 'once' || mode == 'permanent';
}

abstract interface class PlatformRepository {
  Stream<bool> watchAdmin(String uid);
  Stream<CreationAccess> watchAccess(String uid);
  Future<Map> action(String action, [Map<String, Object>? options]);
  Future<String> createGroup(String id, String name, String description);
}

class FirebasePlatformRepository implements PlatformRepository {
  const FirebasePlatformRepository(this._db, this._functions, this._auth);

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  final FirebaseAuth _auth;

  @override
  Stream<bool> watchAdmin(String uid) => _db
      .collection('platformAdmins')
      .doc(uid)
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => !snapshot.metadata.isFromCache)
      .map(
        (snapshot) =>
            _auth.currentUser?.uid == uid && snapshot.data()?['active'] == true,
      )
      .distinct();

  @override
  Stream<CreationAccess> watchAccess(String uid) => _db
      .collection('platformAccess')
      .doc(uid)
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => !snapshot.metadata.isFromCache)
      .map((snapshot) {
        if (_auth.currentUser?.uid != uid) return const CreationAccess();
        final data = snapshot.data();
        final lastRejected = data?['lastRejected'] as Timestamp?;
        return CreationAccess(
          mode: data?['mode'] as String? ?? 'none',
          status: data?['requestStatus'] as String?,
          reason: data?['decisionReason'] as String?,
          retryAt: lastRejected?.toDate().add(const Duration(hours: 24)),
        );
      });

  @override
  Future<Map> action(String action, [Map<String, Object>? options]) =>
      callWorkspace(_functions, _auth, 'managePlatform', {
        'action': action,
        ...?options,
      });

  @override
  Future<String> createGroup(String id, String name, String description) async {
    final result = await callWorkspace(_functions, _auth, 'manageResources', {
      'action': 'createGroup',
      'id': id,
      'name': name,
      'description': description,
    });
    return result['id'] as String;
  }
}

String creationStatus(String? status) => switch (status) {
  'pending' => 'Pendiente',
  'approved' => 'Aprobada',
  'rejected' => 'Rechazada',
  'canceled' => 'Cancelada',
  _ => 'Sin solicitud',
};

String creationMode(String? mode) => switch (mode) {
  'once' => 'Un solo uso',
  'permanent' => 'Permanente',
  _ => 'Sin autorización',
};
