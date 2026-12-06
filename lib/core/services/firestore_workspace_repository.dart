import 'package:cloud_firestore/cloud_firestore.dart';

import '../../features/auth/models/auth_user.dart';
import '../../features/dependents/repositories/firestore_dependents_repository.dart';
import '../../features/exchanges/models/gift_exchange.dart';
import '../../features/exchanges/repositories/draw_results_repository.dart';
import '../../features/exchanges/repositories/firestore_exchange_participation_repository.dart';
import '../../features/groups/models/family_group.dart';
import '../../features/groups/repositories/workspace_repository.dart';
import '../../features/invitations/models/group_invitation.dart';
import '../../features/inclusion/inclusion_repository.dart';
import '../../features/profiles/personal_profiles_repository.dart';

class FirestoreWorkspaceRepository implements WorkspaceRepository {
  const FirestoreWorkspaceRepository(
    this._db, {
    this.drawResults,
    this.inclusion,
  });

  final FirebaseFirestore _db;

  @override
  final DrawResultsRepository? drawResults;

  @override
  final InclusionRepository? inclusion;

  @override
  PersonalProfilesRepository get personalProfiles =>
      FirestorePersonalProfilesRepository(_db);

  @override
  FirestoreDependentsRepository get dependents =>
      FirestoreDependentsRepository(_db);

  @override
  FirestoreExchangeParticipationRepository get participation =>
      FirestoreExchangeParticipationRepository(_db, dependents);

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
    final members = memberList.docs
        .map(
          (doc) => GroupMember(
            doc.id,
            doc['displayName'] as String,
            GroupRole.values.byName(doc['role'] as String),
          ),
        )
        .toList();
    final own = members.where((member) => member.uid == uid).firstOrNull;
    if (own == null) {
      throw const WorkspaceFailure('Tu membresía ya no está activa.');
    }
    return GroupDetails(_group(snapshot), members, own.role);
  }

  @override
  Future<String> createGroup(
    AuthUser user,
    String name,
    String description,
  ) async {
    final group = _groups.doc();
    final batch = _db.batch();
    batch.set(group, {
      'ownerUid': user.uid,
      'name': name.trim(),
      'description': description.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(group.collection('members').doc(user.uid), {
      'uid': user.uid,
      'displayName': _displayName(user),
      'role': GroupRole.owner.name,
      'joinedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_memberships(user.uid).doc(group.id), {
      'groupId': group.id,
      'joinedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return group.id;
  }

  @override
  Future<void> editGroup(String groupId, String name, String description) =>
      _groups.doc(groupId).update({
        'name': name.trim(),
        'description': description.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> changeRole(String groupId, String uid, GroupRole role) => _groups
      .doc(groupId)
      .collection('members')
      .doc(uid)
      .update({'role': role.name});

  @override
  Future<void> leaveGroup(String groupId, String uid) async {
    final batch = _db.batch();
    batch.delete(_groups.doc(groupId).collection('members').doc(uid));
    batch.delete(_memberships(uid).doc(groupId));
    await batch.commit();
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
      throw const WorkspaceFailure('No encontramos ese intercambio.');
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
    return result.docs.map(_exchange).toList();
  }

  @override
  Future<void> createExchange(
    String groupId,
    String creatorUid,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  ) async {
    await _exchanges(groupId).add({
      'creatorUid': creatorUid,
      'name': name.trim(),
      'description': description.trim(),
      'date': Timestamp.fromDate(GiftExchange.calendarDay(date)),
      'status': ExchangeStatus.draft.name,
      'budgetCents': ?budgetCents,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> advanceExchange(String groupId, GiftExchange exchange) async {
    final next = exchange.status.next;
    if (next == null) return;
    final reference = _exchanges(groupId).doc(exchange.id);
    await _db.runTransaction((tx) async {
      final current = await tx.get(reference);
      if (current.data()?['status'] != exchange.status.name) {
        throw const WorkspaceFailure('El estado cambió. Actualiza el grupo.');
      }
      tx.update(reference, {
        'status': next.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> editExchange(
    String groupId,
    String exchangeId,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  ) => _changeOpenExchange(groupId, exchangeId, {
    'name': name.trim(),
    'description': description.trim(),
    'date': Timestamp.fromDate(GiftExchange.calendarDay(date)),
    'budgetCents': budgetCents ?? FieldValue.delete(),
  });

  @override
  Future<void> cancelExchange(String groupId, String exchangeId) =>
      _changeOpenExchange(groupId, exchangeId, {
        'status': ExchangeStatus.canceled.name,
      });

  Future<void> _changeOpenExchange(
    String groupId,
    String exchangeId,
    Map<String, Object> fields,
  ) => _db.runTransaction((tx) async {
    final reference = _exchanges(groupId).doc(exchangeId);
    final doc = await tx.get(reference);
    if (!doc.exists || !_exchange(doc).status.isEditable) {
      throw const WorkspaceFailure('El intercambio ya no admite cambios.');
    }
    tx.update(reference, {
      ...fields,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  });
}
