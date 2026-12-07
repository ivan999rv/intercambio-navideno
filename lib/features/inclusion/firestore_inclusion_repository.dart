import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/services/workspace_callable.dart';
import 'inclusion_repository.dart';

typedef _Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

class FirestoreInclusionRepository implements InclusionRepository {
  const FirestoreInclusionRepository(this._db, this._functions, this._auth);

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  final FirebaseAuth _auth;

  DocumentReference<Map<String, dynamic>> _group(String id) =>
      _db.collection('groups').doc(id);
  DocumentReference<Map<String, dynamic>> _user(String id) =>
      _db.collection('users').doc(id);
  CollectionReference<Map<String, dynamic>> _requests(String id) =>
      _group(id).collection('joinRequests');

  Stream<List<_Doc>> _watch(Query<Map<String, dynamic>> query) => query
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => !snapshot.metadata.isFromCache)
      .map((snapshot) => snapshot.docs);

  InclusionRequest _request(String id, Map<String, dynamic> data) =>
      InclusionRequest(
        id: id,
        groupName: data['groupName'] as String,
        requesterName: data['requesterName'] as String,
        dependentName: data['dependentName'] as String,
        status: InclusionStatus.values.byName(data['status'] as String),
        requestedAt: (data['requestedAt'] as Timestamp).toDate(),
        reminderCount: data['reminderCount'] as int,
        lastReminderAt: (data['lastReminderAt'] as Timestamp?)?.toDate(),
        resolvedAt: (data['resolvedAt'] as Timestamp?)?.toDate(),
        reason: data['reason'] as String?,
      );

  List<InclusionRequest> _sorted(Iterable<_Doc> docs) =>
      docs.map((doc) => _request(doc.id, doc.data())).toList()
        ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));

  @override
  Stream<List<InclusionRequest>> watchMine(
    String groupId,
    String uid,
    String dependentId,
  ) => _watch(_requests(groupId).where('guardianUid', isEqualTo: uid)).map(
    (docs) => _sorted(docs.where((doc) => doc['dependentId'] == dependentId)),
  );

  @override
  Stream<List<InclusionRequest>> watchPending(String groupId) =>
      _watch(_requests(groupId).where('status', isEqualTo: 'pending'))
          .map(_sorted);

  @override
  Stream<InclusionRequest?> watchRequest(String groupId, String requestId) =>
      _requests(groupId)
          .doc(requestId)
          .snapshots(includeMetadataChanges: true)
          .where((doc) => !doc.metadata.isFromCache)
          .map((doc) => doc.exists ? _request(doc.id, doc.data()!) : null);

  @override
  Stream<bool> watchManager(String groupId, String uid) =>
      _group(groupId)
          .collection('members')
          .doc(uid)
          .snapshots(includeMetadataChanges: true)
          .where((doc) => !doc.metadata.isFromCache)
          .map((doc) => const ['owner', 'admin'].contains(doc.data()?['role']))
          .distinct();

  @override
  Stream<bool> watchLinked(String groupId, String uid, String dependentId) {
    final group = _group(groupId);
    return group
        .collection('linkedParticipants')
        .doc('${uid}_$dependentId')
        .snapshots(includeMetadataChanges: true)
        .where((doc) => !doc.metadata.isFromCache)
        .asyncMap((doc) async {
          if (!doc.exists) return false;
          final member = await group
              .collection('members')
              .doc(uid)
              .get(const GetOptions(source: Source.server));
          return member.exists &&
              doc['membershipJoinedAt'] == member['joinedAt'];
        })
        .distinct();
  }

  TocoNotification? _notification(_Doc doc, {bool administrative = false}) {
    final data = doc.data();
    final type = NotificationType.values
        .where((type) => type.name == data['type'])
        .firstOrNull;
    final created = data['createdAt'];
    if (type == null || created is! Timestamp) return null;
    return TocoNotification(
      id: doc.id,
      type: type,
      groupId: data['groupId'] as String? ?? '',
      groupName: data['groupName'] as String? ?? '',
      requestId: doc.data()['requestId'] as String?,
      dependentName: doc.data()['dependentName'] as String?,
      requesterName: doc.data()['requesterName'] as String?,
      exchangeId: doc.data()['exchangeId'] as String?,
      exchangeName: doc.data()['exchangeName'] as String?,
      createdAt: created.toDate(),
      administrative: administrative || data['administrative'] == true,
      reason: doc.data()['reason'] as String?,
    );
  }

  @override
  Stream<NotificationInbox> watchInbox(String uid) {
    final account = _user(uid);
    final subscriptions = <StreamSubscription<dynamic>>[];
    final roles = <String, StreamSubscription<bool>>{};
    final admin = <String, List<StreamSubscription<dynamic>>>{};
    final events = <String, List<TocoNotification>>{};
    final pending = <String, int>{};
    List<TocoNotification> personal = [];
    Set<String> read = {};
    var active = true;
    var loadedPersonal = false;
    var loadedReads = false;
    var loadedMemberships = false;
    late StreamController<NotificationInbox> output;

    void emit() {
      if (!active || !loadedPersonal || !loadedReads || !loadedMemberships) {
        return;
      }
      final unique = {
        for (final event in personal)
          if (!event.administrative || admin.containsKey(event.groupId))
            event.id: event,
        for (final event in events.values.expand((items) => items))
          event.id: event,
      };
      final all = unique.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      output.add(NotificationInbox(all, read, Map.of(pending)));
    }

    void report(Object error) {
      if (active) output.addError(error);
    }

    void stopAdmin(String id) {
      for (final listener
          in admin.remove(id) ?? const <StreamSubscription<dynamic>>[]) {
        unawaited(listener.cancel());
      }
      events.remove(id);
      pending.remove(id);
      emit();
    }

    void adminError(String id, Object error) {
      stopAdmin(id);
      if (error is! FirebaseException || error.code != 'permission-denied') {
        report(error);
      }
    }

    void observeRole(String id) {
      roles[id] = watchManager(id, uid).listen((canManage) {
        if (!canManage) {
          stopAdmin(id);
          return;
        }
        admin[id] = [
          _watch(_group(id).collection('joinEvents')).listen((docs) {
            events[id] = docs
                .map((doc) => _notification(doc, administrative: true))
                .whereType<TocoNotification>()
                .toList();
            emit();
          }, onError: (Object error) => adminError(id, error)),
          watchPending(id).listen((items) {
            pending[id] = items.length;
            emit();
          }, onError: (Object error) => adminError(id, error)),
        ];
      }, onError: (Object error) => adminError(id, error));
    }

    output = StreamController<NotificationInbox>(
      onListen: () {
        subscriptions.addAll([
          _watch(account.collection('notifications')).listen((docs) {
            personal = docs
                .map(_notification)
                .whereType<TocoNotification>()
                .toList();
            loadedPersonal = true;
            emit();
          }, onError: report),
          _watch(account.collection('notificationReads')).listen((docs) {
            read = docs.map((doc) => doc.id).toSet();
            loadedReads = true;
            emit();
          }, onError: report),
          _watch(account.collection('memberships')).listen((docs) {
            final ids = docs.map((doc) => doc.id).toSet();
            for (final removed in roles.keys.toSet().difference(ids)) {
              unawaited(roles.remove(removed)!.cancel());
              stopAdmin(removed);
            }
            for (final added in ids.difference(roles.keys.toSet())) {
              observeRole(added);
            }
            loadedMemberships = true;
            emit();
          }, onError: report),
        ]);
      },
      onCancel: () async {
        active = false;
        await Future.wait(
          [
            ...subscriptions,
            ...roles.values,
            ...admin.values.expand((items) => items),
          ].map((listener) => listener.cancel()),
        );
      },
    );
    return output.stream;
  }

  @override
  Future<void> markRead(String uid, Iterable<String> eventIds) async {
    final account = _user(uid);
    final receipts = account.collection('notificationReads');
    final drawIds = RegExp(r'^[a-f0-9]{32}$');
    final all = eventIds.toSet();
    final ordinary = all.where((id) => !drawIds.hasMatch(id)).toList();
    for (var start = 0; start < ordinary.length; start += 450) {
      final batch = _db.batch();
      for (final id in ordinary.skip(start).take(450)) {
        batch.set(receipts.doc(id), {'readAt': FieldValue.serverTimestamp()});
      }
      await batch.commit();
    }
    final draws = all.where(drawIds.hasMatch).toList();
    for (var start = 0; start < draws.length; start += 15) {
      final ids = draws.skip(start).take(15);
      await _db.runTransaction((tx) async {
        final events = await Future.wait([
          for (final id in ids)
            tx.get(account.collection('notifications').doc(id)),
        ]);
        for (final event in events.where((doc) => doc.exists)) {
          tx.set(receipts.doc(event.id), {
            'readAt': FieldValue.serverTimestamp(),
          });
        }
      });
    }
  }

  @override
  Future<InclusionStatus> act(
    String groupId,
    String subjectId,
    InclusionAction action, {
    String? reason,
  }) async {
    final result = await callWorkspace(_functions, _auth, 'manageInclusion', {
      'groupId': groupId,
      'subjectId': subjectId,
      'action': action.name,
      'reason': ?reason,
    });
    return InclusionStatus.values.byName(result['status'] as String);
  }
}
