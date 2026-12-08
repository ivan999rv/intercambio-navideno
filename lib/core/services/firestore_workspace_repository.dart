import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../features/auth/models/auth_user.dart';
import '../../features/dependents/repositories/firestore_dependents_repository.dart';
import '../../features/exchanges/models/gift_exchange.dart';
import '../../features/exchanges/repositories/draw_results_repository.dart';
import '../../features/exchanges/repositories/firestore_exchange_participation_repository.dart';
import '../../features/groups/models/family_group.dart';
import '../../features/groups/repositories/workspace_repository.dart';
import '../../features/invitations/models/group_invitation.dart';
import '../../features/inclusion/inclusion_repository.dart';
import '../../features/notifications/android_push_controller.dart';
import '../../features/notifications/notification_repository.dart';
import '../../features/profiles/personal_profiles_repository.dart';
import '../../features/platform/platform_repository.dart';
import 'workspace_callable.dart';

class FirestoreWorkspaceRepository
    implements
        WorkspaceRepository,
        LiveWorkspaceRepository,
        PlatformWorkspace,
        NotificationWorkspace,
        PushWorkspace,
        PagedExchangeWorkspace {
  const FirestoreWorkspaceRepository(
    this._db,
    this._functions,
    this._auth, {
    this.drawResults,
    this.inclusion,
    this.androidPush,
  });

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  final FirebaseAuth _auth;
  static const _server = GetOptions(source: Source.server);

  @override
  final DrawResultsRepository? drawResults;

  @override
  final InclusionRepository? inclusion;

  @override
  final AndroidPushController? androidPush;

  @override
  NotificationRepository get notifications =>
      FunctionsNotificationRepository(_functions, _auth);

  @override
  PersonalProfilesRepository get personalProfiles =>
      FirestorePersonalProfilesRepository(_db);

  @override
  FirestoreDependentsRepository get dependents =>
      FirestoreDependentsRepository(_db);

  @override
  FirestoreExchangeParticipationRepository get participation =>
      FirestoreExchangeParticipationRepository(
        _db,
        dependents,
        _functions,
        _auth,
      );

  @override
  PlatformRepository get platform =>
      FirebasePlatformRepository(_db, _functions, _auth);

  CollectionReference<Map<String, dynamic>> get _groups =>
      _db.collection('groups');
  CollectionReference<Map<String, dynamic>> get _codes =>
      _db.collection('inviteCodes');

  CollectionReference<Map<String, dynamic>> _memberships(String uid) =>
      _db.collection('users').doc(uid).collection('memberships');

  String _displayName(AuthUser user) {
    final name = user.displayName?.trim();
    return name == null || name.isEmpty
        ? 'Integrante de Tocó'
        : String.fromCharCodes(name.runes.take(120));
  }

  FamilyGroup _group(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data()!;
    return FamilyGroup(
      snapshot.id,
      data['name'] as String,
      data['description'] as String,
      ownerUid: data['ownerUid'] as String?,
    );
  }

  @override
  Future<List<FamilyGroup>> listGroups(String uid) async {
    final membership = await _memberships(uid)
        .get(const GetOptions(source: Source.server));
    final groups = await Future.wait(
      membership.docs.map(
        (item) =>
            _groups.doc(item.id).get(const GetOptions(source: Source.server)),
      ),
    );
    return groups.where((doc) => doc.exists).map(_group).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<GroupDetails> groupDetails(String groupId, String uid) async {
    final group = _groups.doc(groupId);
    final snapshot = await group.get(const GetOptions(source: Source.server));
    if (!snapshot.exists) {
      throw const WorkspaceFailure('El grupo ya no está disponible.');
    }
    final memberList = await group
        .collection('members')
        .orderBy('displayName')
        .get(const GetOptions(source: Source.server));
    final own = memberList.docs.where((member) => member.id == uid).firstOrNull;
    if (own == null) {
      throw const WorkspaceFailure('Tu membresía ya no está activa.');
    }
    final role = GroupRole.values.byName(own['role'] as String);
    final grants = group.collection('drawGrants');
    final granted = role == GroupRole.owner
        ? {
            for (final doc in (await grants.get(_server)).docs)
              doc.id: doc.data()['joinedAt'],
          }
        : <String, Object?>{};
    final members = [
      for (final doc in memberList.docs)
        GroupMember(
          doc.id,
          doc['displayName'] as String,
          GroupRole.values.byName(doc['role'] as String),
          canRevealDraw:
              doc['role'] == 'admin' && granted[doc.id] == doc['joinedAt'],
        ),
    ];
    return GroupDetails(_group(snapshot), members, role);
  }

  @override
  Stream<GroupAccess?> watchGroupAccess(String groupId, String uid) =>
      Stream<GroupAccess?>.multi((sink) {
        final group = _groups.doc(groupId);
        GroupRole? role;
        Timestamp? joinedAt;
        Timestamp? grantedAt;
        bool signedIn = _auth.currentUser?.uid == uid;
        StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? grant;

        void emit() => sink.add(
          !signedIn || role == null
              ? null
              : (
                  role: role!,
                  canRevealDraw:
                      role == GroupRole.owner ||
                      (role == GroupRole.admin &&
                          joinedAt != null &&
                          joinedAt == grantedAt),
                ),
        );

        final session = _auth.authStateChanges().listen((user) {
          signedIn = user?.uid == uid;
          emit();
        });
        final member = group
            .collection('members')
            .doc(uid)
            .snapshots(includeMetadataChanges: true)
            .listen(
              (doc) {
                final data =
                    doc.metadata.isFromCache || doc.metadata.hasPendingWrites
                    ? null
                    : doc.data();
                final previousRole = role;
                role = switch (data?['role']) {
                  'owner' => GroupRole.owner,
                  'admin' => GroupRole.admin,
                  'member' => GroupRole.member,
                  _ => null,
                };
                joinedAt = data?['joinedAt'] as Timestamp?;
                if (role != previousRole) {
                  final previousGrant = grant;
                  grant = null;
                  unawaited(previousGrant?.cancel());
                  grantedAt = null;
                }
                if (role == GroupRole.admin && grant == null) {
                  grant = group
                      .collection('drawGrants')
                      .doc(uid)
                      .snapshots(includeMetadataChanges: true)
                      .listen(
                        (doc) {
                          grantedAt =
                              doc.metadata.isFromCache ||
                                  doc.metadata.hasPendingWrites
                              ? null
                              : doc.data()?['joinedAt'] as Timestamp?;
                          emit();
                        },
                        onError: (Object _) {
                          grantedAt = null;
                          emit();
                        },
                      );
                }
                emit();
              },
              onError: (Object _) {
                role = null;
                grantedAt = null;
                final previousGrant = grant;
                grant = null;
                unawaited(previousGrant?.cancel());
                emit();
              },
            );
        sink.onCancel = () async {
          await member.cancel();
          await grant?.cancel();
          await session.cancel();
        };
      }).distinct();

  @override
  Future<String> createGroup(AuthUser user, String name, String description) =>
      platform.createGroup(_groups.doc().id, name, description);

  @override
  Future<void> editGroup(String groupId, String name, String description) =>
      _groups.doc(groupId).update({
        'name': name.trim(),
        'description': description.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> changeRole(String groupId, String uid, GroupRole role) =>
      _changeGroupAccess(groupId, uid, switch (role) {
        GroupRole.admin => 'promote',
        GroupRole.member => 'demote',
        GroupRole.owner => throw const WorkspaceFailure(
          'El propietario no se puede modificar.',
        ),
      });

  @override
  Future<void> changeDrawPermission(String groupId, String uid, bool granted) =>
      _changeGroupAccess(groupId, uid, granted ? 'grant' : 'revoke');

  @override
  Future<void> leaveGroup(String groupId, String uid) =>
      _changeGroupAccess(groupId, uid, 'leave');

  Future<void> _changeGroupAccess(
    String groupId,
    String uid,
    String action,
  ) async {
    await callWorkspace(_functions, _auth, 'manageGroupAccess', {
      'groupId': groupId,
      'uid': uid,
      'action': action,
    });
  }

  GroupInvitation _invitation(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    if (data == null) {
      throw const WorkspaceFailure('No encontramos esa invitación.');
    }
    return GroupInvitation(
      code: snapshot.id,
      expiresAt: (data['expiresAt'] as Timestamp).toDate(),
      status: InvitationStatus.values.byName(data['status'] as String),
    );
  }

  void _requireUsable(GroupInvitation invite) {
    if (!invite.canAccept) {
      throw WorkspaceFailure(switch (invite.status) {
        InvitationStatus.used => 'Esta invitación ya se utilizó.',
        InvitationStatus.revoked => 'Esta invitación fue revocada.',
        InvitationStatus.active => 'Esta invitación ya venció.',
      });
    }
  }

  @override
  Future<GroupInvitation> checkInvitation(String code) async {
    final invite = _invitation(
      await _codes.doc(code).get(const GetOptions(source: Source.server)),
    );
    _requireUsable(invite);
    return invite;
  }

  @override
  Future<List<GroupInvitation>> listInvitations(String groupId) async {
    final directory = await _groups
        .doc(groupId)
        .collection('invites')
        .orderBy('createdAt', descending: true)
        .get(const GetOptions(source: Source.server));
    return Future.wait(
      directory.docs.map(
        (doc) async => _invitation(
          await _codes.doc(doc.id).get(const GetOptions(source: Source.server)),
        ),
      ),
    );
  }

  @override
  Future<GroupInvitation> createInvitation(
    String groupId,
    String issuerUid,
  ) async {
    final code = InvitationCode.generate();
    final expiresAt = DateTime.now().add(const Duration(hours: 24));
    final batch = _db.batch();
    batch.set(_codes.doc(code), {
      'groupId': groupId,
      'expiresAt': Timestamp.fromDate(expiresAt),
      'status': InvitationStatus.active.name,
    });
    batch.set(_groups.doc(groupId).collection('invites').doc(code), {
      'issuerUid': issuerUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return GroupInvitation(
      code: code,
      expiresAt: expiresAt,
      status: InvitationStatus.active,
    );
  }

  @override
  Future<void> redeemInvitation(String code, AuthUser user) =>
      _db.runTransaction((tx) async {
        final reference = _codes.doc(code);
        final snapshot = await tx.get(reference);
        _requireUsable(_invitation(snapshot));
        final group = _groups.doc(snapshot['groupId'] as String);
        final member = group.collection('members').doc(user.uid);
        final existing = await tx.get(member);
        if (existing.exists) {
          throw const WorkspaceFailure('Ya perteneces a este grupo.');
        }

        tx.update(reference, {'status': InvitationStatus.used.name});
        tx.update(group.collection('invites').doc(code), {
          'usedBy': user.uid,
          'usedAt': FieldValue.serverTimestamp(),
        });
        tx.set(member, {
          'uid': user.uid,
          'displayName': _displayName(user),
          'role': GroupRole.member.name,
          'joinedAt': FieldValue.serverTimestamp(),
        });
        tx.set(_memberships(user.uid).doc(group.id), {
          'groupId': group.id,
          'inviteCode': code,
          'joinedAt': FieldValue.serverTimestamp(),
        });
      });

  @override
  Future<void> revokeInvitation(String code) =>
      _codes.doc(code).update({'status': InvitationStatus.revoked.name});

  CollectionReference<Map<String, dynamic>> _exchanges(String groupId) =>
      _groups.doc(groupId).collection('exchanges');

  GiftExchange _exchange(DocumentSnapshot<Map<String, dynamic>> doc) =>
      GiftExchange(
        id: doc.id,
        name: doc['name'] as String,
        description: doc['description'] as String,
        date: (doc['date'] as Timestamp).toDate().toUtc(),
        status: ExchangeStatus.values.byName(doc['status'] as String),
        budgetCents: doc.data()!['budgetCents'] as int?,
      );

  @override
  Future<GiftExchange> getExchange(String groupId, String exchangeId) async {
    final doc = await _exchanges(groupId)
        .doc(exchangeId)
        .get(const GetOptions(source: Source.server));
    if (!doc.exists) {
      throw const WorkspaceFailure('El intercambio ya no está disponible.');
    }
    return _exchange(doc);
  }

  @override
  Future<List<GiftExchange>> listExchanges(
    String groupId, {
    DateTime? from,
  }) async {
    final collection = _exchanges(groupId);
    final query = from == null
        ? collection
        : collection.where(
            'date',
            isGreaterThanOrEqualTo: Timestamp.fromDate(
              GiftExchange.calendarDay(from),
            ),
          );
    final result = await query
        .orderBy('date')
        .get(const GetOptions(source: Source.server));
    return result.docs
        .where((doc) => doc['status'] != 'deleting')
        .map(_exchange)
        .toList();
  }

  @override
  Future<void> createExchange(
    String groupId,
    String creatorUid,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  ) => _saveExchange(
    'createExchange',
    groupId,
    _exchanges(groupId).doc().id,
    name,
    description,
    date,
    budgetCents,
  );

  @override
  Future<void> editExchange(
    String groupId,
    String exchangeId,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  ) => _saveExchange(
    'editExchange',
    groupId,
    exchangeId,
    name,
    description,
    date,
    budgetCents,
  );

  Future<void> _saveExchange(
    String action,
    String groupId,
    String exchangeId,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  ) async {
    await callWorkspace(_functions, _auth, 'manageResources', {
      'action': action,
      'groupId': groupId,
      'exchangeId': exchangeId,
      'name': name,
      'description': description,
      'date': GiftExchange.calendarDay(date).millisecondsSinceEpoch,
      'budgetCents': ?budgetCents,
    });
  }

  @override
  Future<void> cancelExchange(String groupId, String exchangeId) async {
    await callWorkspace(_functions, _auth, 'manageResources', {
      'action': 'cancelExchange',
      'groupId': groupId,
      'exchangeId': exchangeId,
    });
  }

  @override
  Stream<List<GiftExchange>> watchExchanges(String groupId) =>
      _watchExchanges(groupId);

  static const _upcomingStatuses = [
    'draft',
    'open',
    'closed',
    'drawn',
    'finished',
  ];

  Stream<List<GiftExchange>> _watchExchanges(
    String groupId, {
    bool includePendingDeletions = false,
    DateTime? from,
    int limit = exchangePageSize + 1,
  }) {
    final collection = _exchanges(groupId);
    final query = from != null
        ? collection
              .where('status', whereIn: _upcomingStatuses)
              .where(
                'date',
                isGreaterThanOrEqualTo: Timestamp.fromDate(
                  GiftExchange.calendarDay(from),
                ),
              )
        : collection.where(
            'status',
            whereIn: [
              ..._upcomingStatuses,
              'canceled',
              if (includePendingDeletions) 'deleting',
            ],
          );
    return query
        .orderBy('date', descending: from == null)
        .limit(limit)
        .snapshots(includeMetadataChanges: true)
        .where((snapshot) => !snapshot.metadata.isFromCache)
        .map((snapshot) => snapshot.docs.map(_exchange).toList());
  }

  @override
  Stream<ExchangePage<GiftExchange>> watchGroupExchanges(
    String groupId,
    int visible,
  ) => _watchExchanges(
    groupId,
    limit: visible + 1,
  ).map((rows) => ExchangePage.window(rows, visible));

  @override
  Stream<ExchangePage<UpcomingExchange>> watchExchangeHistory(
    String uid,
    int visible,
  ) => _watchAccountExchanges(
    uid,
    history: visible,
  ).map((result) => ExchangePage.window(result.$2, visible));

  @override
  Stream<GiftExchange> watchExchange(String groupId, String exchangeId) =>
      _exchanges(groupId).doc(exchangeId).snapshots().map((doc) {
        if (!doc.exists) {
          throw const WorkspaceFailure('El intercambio ya no está disponible.');
        }
        return _exchange(doc);
      });

  @override
  Stream<(List<FamilyGroup>, List<UpcomingExchange>)> watchOverview(
    String uid,
  ) => _watchAccountExchanges(uid);

  Stream<(List<FamilyGroup>, List<UpcomingExchange>)> _watchAccountExchanges(
    String uid, {
    int? history,
  }) => Stream.multi((sink) {
    final groupData = <String, FamilyGroup>{};
    final exchanges = <String, List<GiftExchange>>{};
    final listeners = <String, List<StreamSubscription<Object?>>>{};
    final exchangeListeners =
        <String, StreamSubscription<List<GiftExchange>>>{};
    final from = history == null ? DateTime.now() : null;

    void emit() {
      if (!listeners.keys.every(
        (id) => groupData.containsKey(id) && exchanges.containsKey(id),
      )) {
        return;
      }
      final groups = groupData.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final items =
          [
            for (final group in groups)
              for (final exchange in exchanges[group.id]!)
                UpcomingExchange(group.id, group.name, exchange),
          ]..sort((a, b) {
            final date = a.exchange.date.compareTo(b.exchange.date);
            if (date != 0) return history == null ? date : -date;
            final group = a.groupId.compareTo(b.groupId);
            return group != 0 ? group : b.exchange.id.compareTo(a.exchange.id);
          });
      sink.add((groups, history == null ? items.take(3).toList() : items));
    }

    void clear(String id) {
      final subscriptions = listeners.remove(id) ?? const [];
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
      groupData.remove(id);
      exchanges.remove(id);
      unawaited(exchangeListeners.remove(id)?.cancel());
    }

    final memberships = _memberships(uid)
        .snapshots(includeMetadataChanges: true)
        .where((snapshot) => !snapshot.metadata.isFromCache)
        .listen((snapshot) {
          final ids = snapshot.docs.map((doc) => doc.id).toSet();
          for (final id in listeners.keys.toSet().difference(ids)) {
            clear(id);
          }
          for (final id in ids.difference(listeners.keys.toSet())) {
            void handleError(Object error, StackTrace stack) {
              if (error is FirebaseException &&
                  error.code == 'permission-denied') {
                clear(id);
                emit();
              } else {
                sink.addError(error, stack);
              }
            }

            bool? previousManager;
            void openExchanges(bool manager) {
              if (manager == previousManager || !listeners.containsKey(id)) {
                return;
              }
              previousManager = manager;
              unawaited(exchangeListeners[id]?.cancel());
              // Clear pending-deletion rows immediately when administration is revoked.
              final rows = exchanges[id];
              if (!manager && rows != null) {
                exchanges[id] = rows
                    .where((row) => row.status != ExchangeStatus.deleting)
                    .toList();
                emit();
              }
              exchangeListeners[id] =
                  _watchExchanges(
                    id,
                    includePendingDeletions: manager,
                    from: from,
                    limit: history == null ? 3 : history + 1,
                  ).listen((items) {
                    exchanges[id] = items;
                    emit();
                  }, onError: handleError);
            }

            listeners[id] = [
              _groups
                  .doc(id)
                  .snapshots(includeMetadataChanges: true)
                  .where((doc) => !doc.metadata.isFromCache)
                  .listen((doc) {
                    if (doc.exists) {
                      groupData[id] = _group(doc);
                      emit();
                    }
                  }, onError: handleError),
              if (history != null)
                _groups
                    .doc(id)
                    .collection('members')
                    .doc(uid)
                    .snapshots(includeMetadataChanges: true)
                    .where((doc) => !doc.metadata.isFromCache)
                    .listen((doc) {
                      if (doc.exists) {
                        openExchanges(
                          ['owner', 'admin'].contains(doc.data()?['role']),
                        );
                      } else {
                        clear(id);
                        emit();
                      }
                    }, onError: handleError),
            ];
            if (history == null) openExchanges(false);
          }
          emit();
        }, onError: sink.addError);
    sink.onCancel = () async {
      await memberships.cancel();
      for (final id in listeners.keys.toList()) {
        clear(id);
      }
    };
  });

  Stream<void> _watchChanges(List<Stream<Object?>> streams) =>
      Stream.multi((sink) {
        // Point-in-time loading supplies the initial data. Coalesce later snapshot changes.
        Timer? pending;
        final subscriptions = [
          for (final stream in streams)
            stream.skip(1).listen((_) {
              pending?.cancel();
              pending = Timer(
                const Duration(milliseconds: 80),
                () => sink.add(null),
              );
            }, onError: sink.addError),
        ];
        sink.onCancel = () async {
          pending?.cancel();
          await Future.wait(
            subscriptions.map((subscription) => subscription.cancel()),
          );
        };
      });

  @override
  Stream<void> watchGroupChanges(String groupId) {
    final group = _groups.doc(groupId);
    return _watchChanges([
      group.snapshots(),
      group.collection('members').snapshots(),
      group.collection('linkedParticipants').snapshots(),
    ]);
  }

  @override
  Stream<void> watchRosterChanges(String groupId, String exchangeId) {
    final group = _groups.doc(groupId);
    return _watchChanges([
      group.collection('members').snapshots(),
      group.collection('linkedParticipants').snapshots(),
      _exchanges(groupId)
          .doc(exchangeId)
          .collection('participants')
          .snapshots(),
    ]);
  }

  @override
  Future<void> deleteExchange(String groupId, String exchangeId) async {
    await callWorkspace(_functions, _auth, 'deleteExchange', {
      'groupId': groupId,
      'exchangeId': exchangeId,
    }, timeout: const Duration(minutes: 4));
  }
}
