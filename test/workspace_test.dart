import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride, kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/toco_app.dart';
import 'package:intercambio_navideno/features/auth/controllers/auth_controller.dart';
import 'package:intercambio_navideno/features/auth/models/auth_failure.dart';
import 'package:intercambio_navideno/features/auth/models/auth_user.dart';
import 'package:intercambio_navideno/features/dependents/models/dependent_profile.dart';
import 'package:intercambio_navideno/features/dependents/repositories/dependents_repository.dart';
import 'package:intercambio_navideno/features/exchanges/models/draw_restriction.dart';
import 'package:intercambio_navideno/features/exchanges/models/draw_result.dart';
import 'package:intercambio_navideno/features/exchanges/repositories/draw_results_repository.dart';
import 'package:intercambio_navideno/features/exchanges/screens/administrative_draw_page.dart';
import 'package:intercambio_navideno/features/exchanges/screens/draw_progress_page.dart';
import 'package:intercambio_navideno/features/exchanges/screens/exchange_details_page.dart';
import 'package:intercambio_navideno/features/exchanges/screens/exchange_restrictions_page.dart';
import 'package:intercambio_navideno/features/exchanges/screens/gift_preferences_page.dart';
import 'package:intercambio_navideno/features/exchanges/screens/personal_draw_page.dart';
import 'package:intercambio_navideno/features/exchanges/models/exchange_budget.dart';
import 'package:intercambio_navideno/features/exchanges/models/exchange_participation.dart';
import 'package:intercambio_navideno/features/exchanges/models/gift_exchange.dart';
import 'package:intercambio_navideno/features/exchanges/repositories/exchange_participation_repository.dart';
import 'package:intercambio_navideno/features/groups/models/family_group.dart';
import 'package:intercambio_navideno/features/groups/repositories/workspace_repository.dart';
import 'package:intercambio_navideno/features/groups/screens/group_details_page.dart';
import 'package:intercambio_navideno/features/home/widgets/dashboard_widgets.dart';
import 'package:intercambio_navideno/features/home/dashboard_page.dart';
import 'package:intercambio_navideno/features/inclusion/inclusion_repository.dart';
import 'package:intercambio_navideno/features/invitations/models/group_invitation.dart';
import 'package:intercambio_navideno/features/invitations/screens/join_group_page.dart';
import 'package:intercambio_navideno/features/invitations/services/invitation_platform.dart';
import 'package:intercambio_navideno/features/invitations/services/pending_invitation.dart';
import 'package:intercambio_navideno/shared/widgets/toco_layout.dart';
import 'package:intercambio_navideno/shared/widgets/workspace_widgets.dart';
import 'package:intercambio_navideno/features/profiles/personal_profiles_repository.dart';
import 'package:intercambio_navideno/features/profiles/personal_details.dart';
import 'package:intercambio_navideno/features/profiles/profile_section_page.dart';
import 'package:intercambio_navideno/features/platform/platform_repository.dart';
import 'package:intercambio_navideno/features/exchanges/widgets/secret_paper_access.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_auth_repository.dart';

class _Workspace implements WorkspaceRepository {
  _Workspace({
    this.dependents,
    this.role = GroupRole.owner,
    this.adminWithPermission = false,
    this.drawResults,
    this.personalProfiles,
    this.inclusion,
  });

  @override
  final DependentsRepository? dependents;
  final GroupRole role;
  final bool adminWithPermission;
  final accessUpdates = StreamController<GroupAccess?>.broadcast();
  @override
  final DrawResultsRepository? drawResults;
  @override
  final PersonalProfilesRepository? personalProfiles;
  @override
  final InclusionRepository? inclusion;

  @override
  final _Participation participation = _Participation();

  final groups = <FamilyGroup>[];
  final otherMembers = <GroupMember>[];
  final exchanges = <GiftExchange>[];
  final invites = <GroupInvitation>[];
  int created = 0;
  String? checked;
  String? redeemed;
  String? redeemedBy;
  String? invitationError;
  Completer<void>? checkGate;
  int invitationChecks = 0;
  int groupLists = 0;

  @override
  Future<List<FamilyGroup>> listGroups(String uid) async {
    groupLists++;
    return [...groups];
  }

  @override
  Future<GroupDetails> groupDetails(String groupId, String uid) async =>
      GroupDetails(groups.firstWhere((group) => group.id == groupId), [
        GroupMember(uid, 'Ana Torres', role),
        ...otherMembers,
      ], role);

  @override
  Future<String> createGroup(
    AuthUser user,
    String name,
    String description,
  ) async {
    created++;
    groups.add(FamilyGroup('grupo-$created', name, description));
    return groups.last.id;
  }

  @override
  Future<void> editGroup(String id, String name, String description) async {
    final index = groups.indexWhere((group) => group.id == id);
    groups[index] = FamilyGroup(id, name, description);
  }

  @override
  Stream<GroupAccess?> watchGroupAccess(String groupId, String uid) async* {
    yield (
      role: role,
      canRevealDraw: role == GroupRole.owner || adminWithPermission,
    );
    yield* accessUpdates.stream;
  }

  @override
  Future<void> changeRole(String groupId, String uid, GroupRole role) async {
    final index = otherMembers.indexWhere((member) => member.uid == uid);
    final old = otherMembers[index];
    otherMembers[index] = GroupMember(uid, old.displayName, role);
  }

  @override
  Future<void> changeDrawPermission(
    String groupId,
    String uid,
    bool granted,
  ) async {
    final index = otherMembers.indexWhere((member) => member.uid == uid);
    final old = otherMembers[index];
    otherMembers[index] = GroupMember(
      uid,
      old.displayName,
      old.role,
      canRevealDraw: granted,
    );
  }

  @override
  Future<void> leaveGroup(String groupId, String uid) async =>
      groups.removeWhere((group) => group.id == groupId);

  @override
  Future<List<GroupInvitation>> listInvitations(String groupId) async => [
    ...invites,
  ];

  @override
  Future<GroupInvitation> createInvitation(
    String groupId,
    String issuerUid,
  ) async {
    final invitation = GroupInvitation(
      code: InvitationCode.generate(),
      expiresAt: DateTime.now().add(const Duration(days: 1)),
      status: InvitationStatus.active,
    );
    invites.add(invitation);
    return invitation;
  }

  @override
  Future<GroupInvitation> checkInvitation(String code) async {
    checked = code;
    invitationChecks++;
    await checkGate?.future;
    if (invitationError case final message?) throw WorkspaceFailure(message);
    return GroupInvitation(
      code: code,
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      status: InvitationStatus.active,
    );
  }

  @override
  Future<void> redeemInvitation(String code, AuthUser user) async {
    redeemed = code;
    redeemedBy = user.uid;
    groups.add(const FamilyGroup('invitado', 'Familia de invitación', ''));
  }

  @override
  Future<void> revokeInvitation(String code) async {
    final index = invites.indexWhere((invite) => invite.code == code);
    final existing = invites[index];
    invites[index] = GroupInvitation(
      code: code,
      expiresAt: existing.expiresAt,
      status: InvitationStatus.revoked,
    );
  }

  @override
  Future<List<GiftExchange>> listExchanges(
    String groupId, {
    DateTime? from,
  }) async => exchanges
      .where((exchange) => from == null || !exchange.date.isBefore(from))
      .toList();

  @override
  Future<void> createExchange(
    String groupId,
    String creatorUid,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  ) async {
    exchanges.add(
      GiftExchange(
        id: 'intercambio-${exchanges.length}',
        name: name,
        description: description,
        date: date,
        status: ExchangeStatus.draft,
        budgetCents: budgetCents,
      ),
    );
  }

  void _setStatus(GiftExchange exchange, ExchangeStatus status) {
    final index = exchanges.indexWhere((item) => item.id == exchange.id);
    exchanges[index] = GiftExchange(
      id: exchange.id,
      name: exchange.name,
      description: exchange.description,
      date: exchange.date,
      status: status,
      budgetCents: exchange.budgetCents,
    );
  }

  @override
  Future<GiftExchange> getExchange(String groupId, String exchangeId) async {
    final found = exchanges
        .where((exchange) => exchange.id == exchangeId)
        .firstOrNull;
    if (found == null) {
      throw const WorkspaceFailure('El intercambio ya no está disponible.');
    }
    return found;
  }

  @override
  Future<void> editExchange(
    String groupId,
    String exchangeId,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  ) async {
    final index = exchanges.indexWhere((exchange) => exchange.id == exchangeId);
    exchanges[index] = GiftExchange(
      id: exchangeId,
      name: name,
      description: description,
      date: date,
      status: exchanges[index].status,
      budgetCents: budgetCents,
    );
  }

  @override
  Future<void> cancelExchange(String groupId, String exchangeId) async {
    _setStatus(await getExchange(groupId, exchangeId), ExchangeStatus.canceled);
  }
}

class _PlatformWorkspace extends _Workspace implements PlatformWorkspace {
  @override
  final _TestPlatform platform = _TestPlatform();
}

class _TestPlatform implements PlatformRepository {
  bool administrator = false;
  CreationAccess access = const CreationAccess();
  final roles = StreamController<bool>.broadcast();
  final permissions = StreamController<CreationAccess>.broadcast();
  final actions = <String>[];

  @override
  Stream<bool> watchAdmin(String uid) => Stream.multi((sink) {
    sink.add(administrator);
    final sub = roles.stream.listen(sink.add);
    sink.onCancel = sub.cancel;
  });

  @override
  Stream<CreationAccess> watchAccess(String uid) => Stream.multi((sink) {
    sink.add(access);
    final sub = permissions.stream.listen(sink.add);
    sink.onCancel = sub.cancel;
  });

  @override
  Future<Map> action(String action, [Map<String, Object>? options]) async {
    actions.add(action);
    if (action == 'request') {
      permissions.add(const CreationAccess(status: 'pending'));
    }
    if (action == 'cancel') {
      permissions.add(const CreationAccess(status: 'canceled'));
    }
    return {
      'users': 4,
      'groups': 1,
      'exchanges': 2,
      'creators': 1,
      'pending': 1,
    };
  }

  @override
  Future<String> createGroup(
    String id,
    String name,
    String description,
  ) async => id;
}

class _LiveWorkspace extends _Workspace implements LiveWorkspaceRepository {
  _LiveWorkspace({super.drawResults});

  final changes = StreamController<void>.broadcast();
  bool interruptNextDeletion = false;

  @override
  Stream<(List<FamilyGroup>, List<UpcomingExchange>)> watchOverview(
    String uid,
  ) async* {
    (List<FamilyGroup>, List<UpcomingExchange>) snapshot() => (
      groups,
      [
        for (final item in exchanges)
          if (item.status != ExchangeStatus.deleting ||
              groups.single.ownerUid == uid)
            UpcomingExchange(groups.single.id, groups.single.name, item),
      ],
    );
    yield snapshot();
    await for (final _ in changes.stream) {
      yield snapshot();
    }
  }

  @override
  Stream<List<GiftExchange>> watchExchanges(String groupId) =>
      Stream.value(exchanges);

  @override
  Stream<GiftExchange> watchExchange(String groupId, String exchangeId) =>
      Stream.multi((sink) {
        void emit() {
          final found = exchanges
              .where((exchange) => exchange.id == exchangeId)
              .firstOrNull;
          if (found == null) {
            sink.addError(
              const WorkspaceFailure('El intercambio ya no está disponible.'),
            );
          } else {
            sink.add(found);
          }
        }

        final subscription = changes.stream.listen((_) => emit());
        sink.onCancel = subscription.cancel;
        emit();
      });

  @override
  Stream<void> watchGroupChanges(String groupId) => changes.stream;

  @override
  Stream<void> watchRosterChanges(String groupId, String exchangeId) =>
      changes.stream;

  @override
  Future<void> deleteExchange(String groupId, String exchangeId) async {
    if (interruptNextDeletion) {
      interruptNextDeletion = false;
      _setStatus(
        await getExchange(groupId, exchangeId),
        ExchangeStatus.deleting,
      );
      changes.add(null);
      throw const WorkspaceFailure('Se interrumpió la limpieza.');
    }
    exchanges.removeWhere((exchange) => exchange.id == exchangeId);
    changes.add(null);
  }
}

class _DrawResults implements DrawResultsRepository {
  int publications = 0;
  VoidCallback? onPublish;
  final reveals = <String?>[];
  final personalRequests = <String>[];
  List<DrawGiver> visibleGifts = [(id: 'account_cuenta-1', name: 'Ana Torres')];
  Completer<void>? personalReadGate;
  final revealGates = <String, Completer<void>>{};
  bool hasPreferences = true;

  @override
  Future<void> finalize(String groupId, String exchangeId) async {
    publications++;
    onPublish?.call();
  }

  @override
  Future<List<DrawGiver>> myGifts(String groupId, String exchangeId) async =>
      visibleGifts;

  @override
  Future<PersonalDrawResult> personalResult(
    String groupId,
    String exchangeId,
    String giverId, {
    bool includeProfile = false,
  }) async {
    personalRequests.add(giverId);
    await personalReadGate?.future;
    return PersonalDrawResult(
      recipientName: 'Destino privado',
      deliveryDate: DateTime.utc(2027, 12, 24),
      budgetCents: 45000,
      notes: hasPreferences
          ? const GiftPreferences(likes: 'Libros de historia')
          : null,
      profile: includeProfile && hasPreferences
          ? const PersonalDetails(
              values: {
                ProfileField.avatar: 'gift',
                ProfileField.hobbies: 'Cocinar',
              },
            )
          : null,
    );
  }

  bool feasible = true;

  @override
  Future<DrawValidation> validate(String groupId, String exchangeId) async =>
      (feasible: feasible, blockedNames: const <String>[]);

  @override
  Future<SharedGiftDetails> participantPreferences(
    String groupId,
    String exchangeId,
    String participantId,
  ) async => (
    notes: const GiftPreferences(likes: 'Libros compartidos'),
    profile: null,
  );

  @override
  Future<List<DrawGiver>> givers(String groupId, String exchangeId) async =>
      const [
        (id: 'account_cuenta-1', name: 'Ana Torres'),
        (id: 'linked_persona-2', name: 'Elena García'),
      ];

  @override
  Future<RevealedAssignment> reveal(
    String groupId,
    String exchangeId, {
    required String giverId,
  }) async {
    reveals.add(giverId);
    await revealGates[giverId]?.future;
    return (
      giverId: giverId,
      recipientName: giverId == 'account_cuenta-1'
          ? 'Persona destino A'
          : 'Persona destino B',
    );
  }
}

class _Participation implements ExchangeParticipationRepository {
  final eligible = <ExchangeParticipant>[];
  final entries = <String, Set<String>>{};
  final privateNotes = <(String, String), GiftPreferences>{};
  final restrictions = <String, Set<DrawRestriction>>{};

  @override
  Future<Set<DrawRestriction>> listRestrictions(
    String groupId,
    String exchangeId,
  ) async => {...?restrictions[exchangeId]};

  @override
  Future<void> addRestrictions(
    String groupId,
    String exchangeId,
    Set<DrawRestriction> edges,
  ) async {
    restrictions
        .putIfAbsent(exchangeId, () => <DrawRestriction>{})
        .addAll(edges);
  }

  @override
  Future<void> removeRestriction(
    String groupId,
    String exchangeId,
    DrawRestriction restriction,
  ) async {
    restrictions[exchangeId]?.remove(restriction);
  }

  @override
  Future<void> replaceRestrictions(
    String groupId,
    String exchangeId, {
    required Set<DrawRestriction> remove,
    required Set<DrawRestriction> add,
  }) async {
    restrictions.putIfAbsent(exchangeId, () => {})
      ..removeAll(remove)
      ..addAll(add);
  }

  @override
  Future<ExchangeRoster> loadRoster(String groupId, String exchangeId) async =>
      ExchangeRoster([...eligible], {...?entries[exchangeId]});

  @override
  Future<void> saveSelection(
    String groupId,
    String exchangeId, {
    required Set<String> add,
    required Set<String> remove,
  }) async {
    entries.putIfAbsent(exchangeId, () => <String>{})
      ..addAll(add)
      ..removeAll(remove);
  }

  @override
  Future<GiftPreferences> loadPreferences(
    String groupId,
    String exchangeId,
    String participantId,
  ) async =>
      privateNotes[(exchangeId, participantId)] ?? const GiftPreferences();

  @override
  Future<void> savePreferences(
    String groupId,
    String exchangeId,
    String participantId,
    GiftPreferences preferences,
  ) async {
    privateNotes[(exchangeId, participantId)] = preferences;
  }
}

class _PersonalProfiles implements PersonalProfilesRepository {
  final entries = <(String, String?), PersonalDetails>{};

  @override
  Future<PersonalDetails> load(String uid, {String? dependentId}) async =>
      entries[(uid, dependentId)] ?? const PersonalDetails();

  @override
  Future<void> save(
    String uid,
    ProfileChanges changes, {
    String? dependentId,
  }) async {
    entries[(uid, dependentId)] = (await load(
      uid,
      dependentId: dependentId,
    )).apply(changes);
  }
}

class _Dependents implements DependentsRepository {
  final profiles = <String, DependentProfile>{};
  final details = <String, PersonalDetails>{};
  final links = <String, Set<String>>{};
  final additionalLinks = <LinkedParticipant>[];
  int readsToFail = 0;
  int creates = 0;
  int edits = 0;
  bool failEdit = false;
  Completer<void>? createGate;

  @override
  Future<List<DependentProfile>> listDependents(String uid) async {
    if (readsToFail > 0) {
      readsToFail--;
      throw const WorkspaceFailure('No se pudo consultar Personas a mi cargo.');
    }
    return profiles.values.toList();
  }

  @override
  Future<void> createDependent(
    String uid,
    String name,
    int? age, {
    bool? shareAge,
  }) async {
    creates++;
    await createGate?.future;
    final id = 'persona-$creates';
    profiles[id] = DependentProfile(
      id: id,
      displayName: name,
      age: age,
      active: true,
    );
    if (age != null || shareAge != null) {
      details[id] = const PersonalDetails().applyDependentAge(
        previous: null,
        age: age,
        share: shareAge,
      );
    }
  }

  @override
  Future<PersonalDetails> loadDependentDetails(String uid, String id) async =>
      details[id] ?? const PersonalDetails();

  @override
  Future<bool> editDependent(
    String uid,
    DependentProfile original,
    String name,
    int? age, {
    required ProfileChanges changes,
  }) async {
    if (failEdit) throw const WorkspaceFailure('No se pudo guardar el perfil.');
    edits++;
    final id = original.id;
    final previous = profiles[id]!;
    details[id] = (await loadDependentDetails(
      uid,
      id,
    )).applyDependentChanges(changes, previousAge: previous.age, age: age);
    profiles[id] = DependentProfile(
      id: id,
      displayName: name,
      age: age,
      active: true,
    );
    return true;
  }

  @override
  Future<void> deactivateDependent(String uid, String id) async {
    final profile = profiles[id]!;
    profiles[id] = DependentProfile(
      id: id,
      displayName: profile.displayName,
      age: profile.age,
      active: false,
    );
  }

  @override
  Future<Set<String>> linkedGroups(String uid, String id) async => {
    ...?links[id],
  };

  @override
  Future<void> linkDependent(String uid, String id, String groupId) async {
    links.putIfAbsent(id, () => <String>{}).add(groupId);
  }

  @override
  Future<void> synchronizeDependent(String uid, String id) async {}

  @override
  Future<List<LinkedParticipant>> listGroupParticipants(String groupId) async =>
      [
        ...additionalLinks,
        for (final profile in profiles.values)
          if (profile.active && links[profile.id]?.contains(groupId) == true)
            LinkedParticipant(
              id: '${verifiedUser.uid}_${profile.id}',
              dependentId: profile.id,
              guardianUid: verifiedUser.uid,
              displayName: profile.displayName,
              linkedAt: DateTime(2026, 12, 2),
            ),
      ];
}

class _InvitationStore implements PendingInvitationStore {
  String? entry;
  bool failWrites = false;

  @override
  Future<String?> read() async => entry;

  @override
  Future<void> write(String? value) async {
    if (failWrites) throw StateError('Almacenamiento no disponible');
    entry = value;
  }
}

Uri _invitationLink(String code) =>
    InvitationCode.link(Uri.https('toco-aaae8.web.app'), code);

Future<void> _start(
  WidgetTester tester,
  _Workspace repository, {
  FakeAuthRepository? auth,
  Uri? link,
  Future<Uri?> Function()? loadInitialInvitation,
  PendingInvitationStore? store,
  Future<void> Function(String, String)? authorizeRegistration,
}) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final session = auth ?? FakeAuthRepository(initialUser: verifiedUser);
  await tester.pumpWidget(
    TocoApp(
      initialize: () async {},
      createSession: () => AuthController(session, null, authorizeRegistration),
      createWorkspace: () => repository,
      initialInvitationUri: link,
      loadInitialInvitation: loadInitialInvitation,
      invitationStore: store ?? _InvitationStore(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _show(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      160,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _show(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

class _Inclusion implements InclusionRepository {
  final changes = StreamController<void>.broadcast();
  final receiptIds = <String>{};
  final history = <InclusionRequest>[];
  final events = <TocoNotification>[];
  int pending = 0;
  bool manager = false;
  bool linked = false;

  Stream<T> _watch<T>(T Function() value) async* {
    yield value();
    yield* changes.stream.map((_) => value());
  }

  @override
  Stream<List<InclusionRequest>> watchMine(
    String groupId,
    String uid,
    String dependentId,
  ) => _watch(() => [...history]);

  @override
  Stream<List<InclusionRequest>> watchPending(String groupId) => _watch(
    () => history
        .where((item) => item.status == InclusionStatus.pending)
        .toList(),
  );

  @override
  Stream<InclusionRequest?> watchRequest(String groupId, String requestId) =>
      _watch(() => history.where((item) => item.id == requestId).firstOrNull);

  @override
  Stream<bool> watchManager(String groupId, String uid) =>
      _watch(() => manager);

  @override
  Stream<bool> watchLinked(String groupId, String uid, String dependentId) =>
      _watch(() => linked);

  @override
  Stream<NotificationInbox> watchInbox(String uid) => _watch(
    () => NotificationInbox([...events], {...receiptIds}, {'g1': pending}),
  );

  @override
  Future<void> markRead(String uid, Iterable<String> eventIds) async {
    receiptIds.addAll(eventIds);
    changes.add(null);
  }

  @override
  Future<InclusionStatus> act(
    String groupId,
    String subjectId,
    InclusionAction action, {
    String? reason,
  }) async {
    final status = switch (action) {
      InclusionAction.submit ||
      InclusionAction.remind => InclusionStatus.pending,
      InclusionAction.cancel => InclusionStatus.canceled,
      InclusionAction.approve => InclusionStatus.accepted,
      InclusionAction.reject => InclusionStatus.rejected,
    };
    linked = status == InclusionStatus.accepted;
    history.insert(
      0,
      InclusionRequest(
        id: 'solicitud',
        groupName: 'Familia',
        requesterName: 'Ana Ruiz',
        dependentName: 'Camila Ruiz',
        status: status,
        requestedAt: DateTime.now(),
        reminderCount: 0,
        reason: reason,
      ),
    );
    changes.add(null);
    return status;
  }
}

void main() {
  testWidgets(
    'la animación espera al servidor y permite reintentar un fallo de red',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final replies = [Completer<void>(), Completer<void>()];
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: DrawProgressPage(
            exchangeName: 'Intercambio de prueba',
            publish: () => replies[attempts++].future,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Mezclando los papelitos'), findsOneWidget);
      expect(find.text('¡El sorteo está listo!'), findsNothing);
      replies[0].completeError(
        const WorkspaceFailure('Conexión interrumpida.'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Conexión interrumpida.'), findsOneWidget);
      await tester.tap(find.text('Reintentar sorteo'));
      await tester.pump(const Duration(seconds: 6));
      expect(
        find.textContaining('El servidor sigue trabajando'),
        findsOneWidget,
      );
      expect(find.text('¡El sorteo está listo!'), findsNothing);
      expect(attempts, 2);
      replies[1].complete();
      await tester.pumpAndSettle();
      expect(find.text('¡El sorteo está listo!'), findsOneWidget);
    },
  );

  testWidgets(
    'un resultado que llega mientras el regalo está oculto se descarta',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 790);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final repository = _DrawResults()..personalReadGate = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: PersonalDrawPage(
            repository: repository,
            groupId: 'g1',
            exchangeId: 'regalos',
            giver: (id: 'linked_persona-2', name: 'Elena García'),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'Abrir mi papelito',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(repository.personalRequests, ['linked_persona-2']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      repository.personalReadGate!.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Destino privado'), findsNothing);
      expect(find.text('Abrir mi papelito'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'una novedad abre solo el papelito autorizado sin repetir la animación',
    (tester) async {
      final repository = _DrawResults();
      await tester.pumpWidget(
        MaterialApp(
          home: PersonalDrawPage(
            repository: repository,
            groupId: 'g1',
            exchangeId: 'regalos',
            giver: (id: 'linked_persona-2', name: 'Elena García'),
            openFromNotification: true,
          ),
        ),
      );
      await tester.pump();
      expect(repository.personalRequests, ['linked_persona-2']);
      expect(find.text('Destino privado'), findsOneWidget);
      expect(find.text('Abrir mi papelito'), findsNothing);
    },
  );

  testWidgets(
    'Inicio comparte columnas entre acciones y secciones en anchos intermedios',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(768, 1600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = _Workspace()
        ..groups.add(
          const FamilyGroup(
            'g1',
            'Familia de varias generaciones',
            'Organizamos aquí las celebraciones de la familia.',
          ),
        )
        ..exchanges.add(
          GiftExchange(
            id: 'regalos',
            name: 'Intercambio familiar de fin de año',
            description: '',
            status: ExchangeStatus.open,
            date: GiftExchange.calendarDay(DateTime.now())
                .add(const Duration(days: 3)),
          ),
        );
      await _start(tester, repo);
      final create = find.widgetWithText(WorkspaceCard, 'Crear grupo');
      final join = find.widgetWithText(WorkspaceCard, 'Unirme a un grupo');
      final group = find.byType(HomeGroupCard);
      final exchange = find.byType(HomeExchangeCard);
      for (final width in [768.0, 900.0, 1024.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 1600);
        await tester.pumpAndSettle();
        expect(tester.getRect(create).left, tester.getRect(group).left);
        expect(tester.getRect(join).left, tester.getRect(exchange).left);
        expect(tester.getRect(group).width, tester.getRect(exchange).width);
        expect(
          tester.getRect(group).top,
          tester.getRect(exchange).top,
          reason: 'Primeras tarjetas a $width px',
        );
        expect(
          tester.getTopLeft(find.text('Mis grupos')).dy,
          tester.getTopLeft(find.text('Próximos intercambios')).dy,
        );
      }
      tester.view.physicalSize = const Size(430, 1600);
      await tester.pumpAndSettle();
      expect(tester.getRect(group).left, tester.getRect(exchange).left);
      expect(tester.getRect(group).width, tester.getRect(exchange).width);
      expect(
        tester.getRect(group).bottom,
        lessThan(tester.getRect(exchange).top),
      );
      tester.view.physicalSize = const Size(320, 2500);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      expect(tester.getRect(group).width, tester.getRect(exchange).width);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'el grupo une integrantes y vínculos vigentes y conserva las acciones autorizadas',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final dep = _Dependents();
      for (final id in ['vínculo', 'duplicado']) {
        dep.additionalLinks.add(
          LinkedParticipant(
            id: id,
            dependentId: 'perfil',
            guardianUid: 'tutora',
            displayName: 'Gael Hernández',
            linkedAt: DateTime(2026, 12, 2),
          ),
        );
      }
      dep.additionalLinks.add(
        LinkedParticipant(
          id: 'externo',
          dependentId: 'perfil',
          guardianUid: 'externo',
          displayName: 'Persona sin membresía',
          linkedAt: DateTime(2026, 12, 2),
        ),
      );
      final inclusion = _Inclusion()..manager = true;
      addTearDown(inclusion.changes.close);
      await inclusion.act('g1', 'perfil', InclusionAction.submit);
      final repo = _Workspace(inclusion: inclusion, dependents: dep)
        ..groups.add(
          const FamilyGroup('g1', 'Familia', 'Organización de fin de año'),
        )
        ..otherMembers.addAll([
          const GroupMember(
            'tutora',
            'Camila Alejandra Ruiz Hernández',
            GroupRole.member,
          ),
          const GroupMember(
            'tutora',
            'Camila Alejandra Ruiz Hernández',
            GroupRole.member,
          ),
        ]);
      await _start(tester, repo);
      await _tap(tester, find.text('Familia'));
      expect(find.text('3 personas activas'), findsOneWidget);
      expect(find.text('Solicitudes pendientes (1)'), findsOneWidget);
      expect(find.text('Integrantes'), findsOneWidget);
      expect(find.text('Gael Hernández'), findsOneWidget);
      expect(
        find.text('Persona a cargo de Camila Alejandra Ruiz Hernández'),
        findsOneWidget,
      );
      expect(find.text('Persona sin membresía'), findsNothing);
      expect(
        find.byTooltip(
          'Administrar permisos de Camila Alejandra Ruiz Hernández',
        ),
        findsOneWidget,
      );
      expect(find.text('Personas vinculadas al grupo'), findsNothing);
      await _show(tester, find.text('Crear intercambio'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('un integrante ve solo sus acciones a 320 px y texto al 200 %', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 850);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final inclusion = _Inclusion();
    addTearDown(inclusion.changes.close);
    final repo =
        _Workspace(
            inclusion: inclusion,
            dependents: _Dependents(),
            role: GroupRole.member,
          )
          ..groups.add(
            const FamilyGroup(
              'g1',
              'Familia de varios hogares y generaciones',
              'Aquí organizamos el encuentro anual y las entregas de regalos de la familia.',
            ),
          );
    await tester.pumpWidget(
      MaterialApp(
        home: GroupDetailsPage(
          repository: repo,
          groupId: 'g1',
          user: verifiedUser,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _show(tester, find.text('Vincular persona'));
    expect(find.text('Invitar integrantes'), findsNothing);
    expect(find.text('Editar grupo'), findsNothing);
    expect(find.textContaining('Solicitudes pendientes'), findsNothing);
    await _show(tester, find.text('Aún no hay intercambios'));
    expect(find.text('Crear intercambio'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'la campana actualiza lecturas sin resolver solicitudes a 320 px y 200 %',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 850);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final inbox = _Inclusion()..pending = 3;
      addTearDown(inbox.changes.close);
      for (final (id, type) in [
        ('evento1', NotificationType.requested),
        ('evento2', NotificationType.reminded),
      ]) {
        inbox.events.add(
          TocoNotification(
            id: id,
            type: type,
            groupId: 'g1',
            groupName: 'Familia',
            requestId: 'solicitud',
            dependentName: 'Camila Ruiz',
            requesterName: 'Ana Ruiz',
            createdAt: DateTime(2026, 12, 4),
            administrative: true,
          ),
        );
      }
      final repository = _Workspace(inclusion: inbox);
      await _start(tester, repository);
      await _tap(tester, find.byTooltip('Notificaciones sin leer: 2'));
      expect(find.text('Solicitudes pendientes (3)'), findsOneWidget);
      await _tap(tester, find.text('Marcar todas como leídas'));
      expect(inbox.receiptIds, {'evento1', 'evento2'});
      await tester.drag(find.byType(ListView).last, const Offset(0, 550));
      await tester.pumpAndSettle();
      expect(find.text('Sin leer (0)'), findsOneWidget);
      expect(find.text('Solicitudes pendientes (3)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, find.byType(BackButton));
      expect(find.byTooltip('Notificaciones'), findsOneWidget);
      await _tap(tester, find.text('Intercambios'));
      await _tap(tester, find.text('Inicio'));
      expect(find.byTooltip('Notificaciones'), findsOneWidget);
    },
  );

  testWidgets(
    'la vinculación desde el grupo solicita autorización y actualiza el vínculo al recibirla',
    (tester) async {
      final inclusion = _Inclusion();
      addTearDown(inclusion.changes.close);
      final dependents = _Dependents()
        ..profiles['perfil'] = const DependentProfile(
          id: 'perfil',
          displayName: 'Camila Ruiz',
          active: true,
        );
      final repository = _Workspace(
        dependents: dependents,
        role: GroupRole.member,
        inclusion: inclusion,
      )..groups.add(const FamilyGroup('g1', 'Familia', ''));
      await _start(tester, repository);
      await _tap(tester, find.text('Familia'));
      await _tap(tester, find.text('Vincular persona'));
      await _tap(tester, find.text('Vincular persona'));
      await _tap(tester, find.text('Solicitar incorporación'));
      expect(inclusion.history.single.status, InclusionStatus.pending);
      expect(find.textContaining('Próximo recordatorio'), findsOneWidget);
      final reminder = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Reenviar recordatorio'),
      );
      expect(reminder.onPressed, isNull);
      await inclusion.act('g1', 'solicitud', InclusionAction.approve);
      await tester.pumpAndSettle();
      expect(find.text('Incorporación autorizada'), findsOneWidget);
      expect(find.text('Solicitar incorporación'), findsNothing);
    },
  );

  testWidgets(
    'el formulario de intercambio permite editar con teclado a 320 px y 200 %',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repository = _Workspace()
        ..groups.add(const FamilyGroup('g1', 'Familia', ''));
      await _start(tester, repository);
      await _tap(tester, find.text('Familia'));
      await _tap(tester, find.text('Crear intercambio'));
      final name = find.byType(TextFormField).first;
      await _tap(tester, name);
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      await tester.enterText(name, 'Regalos familiares');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Elegir fecha'));
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'perfil personal y perfil a cargo guardan preferencias independientes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 780);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final profiles = _PersonalProfiles();
      final dependents = _Dependents()
        ..profiles['tutora'] = const DependentProfile(
          id: 'tutora',
          displayName: 'Luz',
          age: 9,
          active: true,
        );
      await _start(
        tester,
        _Workspace(dependents: dependents, personalProfiles: profiles),
      );
      await _tap(tester, find.text('Perfil'));
      await _tap(tester, find.text('Sobre mí'));
      await _tap(tester, find.text('Regalo'));
      final age = find.byKey(const ValueKey(ProfileField.age));
      await tester.ensureVisible(age);
      await tester.enterText(age, '121');
      await _tap(tester, find.text('Guardar cambios'));
      expect(
        find.text('Escribe una edad entera entre 0 y 120.'),
        findsOneWidget,
      );
      await tester.ensureVisible(age);
      await tester.enterText(age, '42');
      await tester.pump();
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Compartir edad'),
            )
            .value,
        isTrue,
      );
      await _tap(tester, find.text('Guardar cambios'));
      final own = await profiles.load(verifiedUser.uid);
      expect(own.avatar, ProfileAvatar.gift);
      expect(own.values[ProfileField.age], 42);
      expect(own.shared, {ProfileField.age, ProfileField.avatar});

      await _tap(tester, find.text('Inicio'));
      await _tap(tester, find.byTooltip('Menú principal'));
      await _tap(tester, find.text('Personas a mi cargo'));
      await _tap(tester, find.byTooltip('Editar perfil de Luz'));
      await _tap(tester, find.text('Lista de regalos'));
      final wishes = find.byKey(const ValueKey(ProfileField.wishlist));
      await _show(tester, wishes);
      await tester.enterText(wishes, 'Rompecabezas');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Guardar cambios'));
      final managed = await dependents.loadDependentDetails(
        verifiedUser.uid,
        'tutora',
      );
      expect(managed.text(ProfileField.wishlist), 'Rompecabezas');
      expect(managed.shared, {ProfileField.wishlist});
      expect(
        (await profiles.load(verifiedUser.uid)).text(ProfileField.wishlist),
        isEmpty,
      );
    },
  );
  test('valida el nombre y conserva la edad como un entero opcional', () {
    expect(DependentProfile.validateName('   '), isNotNull);
    expect(DependentProfile.validateName('Ana\nMaría'), isNotNull);
    expect(DependentProfile.validateName('Álvaro'), isNull);
    for (final invalid in ['-1', '1.5', '121', 'cinco']) {
      expect(DependentProfile.validateAge(invalid), isNotNull);
    }
    for (final valid in ['', '0', '120']) {
      expect(DependentProfile.validateAge(valid), isNull);
    }
  });

  test('los códigos seguros son válidos y el enlace conserva el código', () {
    final generated = List.generate(50, (_) => InvitationCode.generate());
    expect(generated.toSet(), hasLength(50));
    final code = generated.first;
    expect(InvitationCode.normalize(code.toLowerCase()), code);
    expect(InvitationCode.normalize('invalido'), isNull);
    expect(
      InvitationCode.fromLink(
        Uri.parse('https://toco-aaae8.web.app/#invite=invalido'),
      ),
      isNull,
    );
    final link = InvitationCode.link(
      Uri.parse('http://localhost:5000/otra?x=1'),
      code,
    );
    expect(link.toString(), 'http://localhost:5000/#invite=$code');
    expect(InvitationCode.fromLink(link), code);
  });

  test('el presupuesto es opcional y usa centavos sin redondeo flotante', () {
    expect(
      GiftExchange.calendarDay(DateTime(2027, 1, 24, 18)),
      DateTime.utc(2027, 1, 24),
    );
    expect(ExchangeBudget.parse(' '), isNull);
    expect(ExchangeBudget.label(null), 'Sin presupuesto establecido');
    expect(ExchangeBudget.parse('125.50'), 12550);
    expect(ExchangeBudget.parse('125,5'), 12550);
    expect(ExchangeBudget.parse(ExchangeBudget.input(123450)), 123450);
    expect(ExchangeBudget.parse('1000000'), ExchangeBudget.maxCents);
    expect(ExchangeBudget.label(123450), '\$1,234.50 MXN');
    expect(() => ExchangeBudget.parse('-1'), throwsFormatException);
    expect(() => ExchangeBudget.parse('1.001'), throwsFormatException);
  });

  testWidgets('dashboard, grupo, edición y navegación de escritorio', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 870);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repository = _Workspace();
    await _start(tester, repository);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Tu primera sorpresa te espera'), findsOneWidget);
    expect(find.text('Las sorpresas están por llegar.'), findsOneWidget);
    expect(
      find.text('Aquí aparecerán tus próximos intercambios.'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Crear grupo'));
    await tester.enterText(
      find.byType(TextFormField).first,
      'Familia ficticia',
    );
    await _tap(tester, find.widgetWithText(FilledButton, 'Crear grupo'));
    expect(repository.created, 1);
    expect(
      tester
          .widget<TocoSectionTitle>(
            find.widgetWithText(TocoSectionTitle, 'Integrantes'),
          )
          .count,
      1,
    );
    expect(find.text('Propietario'), findsOneWidget);
    await _tap(tester, find.text('Editar grupo'));
    await tester.enterText(
      find.byType(TextFormField).first,
      'Familia actualizada',
    );
    await _tap(tester, find.text('Guardar cambios'));
    expect(find.text('Familia actualizada'), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Familia actualizada'), findsOneWidget);
    await _tap(tester, find.text('Intercambios'));
    expect(find.text('Aún no tienes intercambios.'), findsOneWidget);
    await _tap(tester, find.text('Perfil'));
    expect(find.text('Cerrar sesión'), findsOneWidget);
  });

  testWidgets(
    'el enlace sobrevive al registro, la verificación y un reinicio',
    (tester) async {
      final repository = _Workspace();
      final code = InvitationCode.generate();
      final store = _InvitationStore();
      final auth = FakeAuthRepository();
      final preparations = <(String, String)>[];
      await _start(
        tester,
        repository,
        auth: auth,
        link: _invitationLink(code),
        store: store,
        authorizeRegistration: (code, email) async =>
            preparations.add((code, email)),
      );
      expect(jsonDecode(store.entry!), {'code': code, 'uid': null});
      expect(find.text('Iniciar sesión'), findsOneWidget);
      await _tap(tester, find.text('¿No tienes cuenta? Regístrate'));
      for (final (index, input) in [
        (1, 'Ana Torres'),
        (2, 'ana@example.test'),
        (3, 'clave-ficticia'),
        (4, 'clave-ficticia'),
      ]) {
        final field = find.byType(TextFormField).at(index);
        await tester.ensureVisible(field);
        await tester.enterText(field, input);
      }
      await _tap(tester, find.text('Crear cuenta'));
      expect(preparations, [(code, 'ana@example.test')]);
      expect(find.text('Verifica tu correo'), findsOneWidget);
      expect(repository.checked, isNull);
      expect(jsonDecode(store.entry!), {'code': code, 'uid': verifiedUser.uid});

      final restored = FakeAuthRepository(initialUser: auth.currentUser)
        ..verifiedOnRefresh = true;
      await tester.pumpWidget(const SizedBox.shrink());
      await _start(tester, repository, auth: restored, store: store);
      expect(find.text('Verifica tu correo'), findsOneWidget);
      await _tap(tester, find.text('Ya verifiqué mi correo'));
      expect(repository.checked, code);
      expect(repository.redeemed, isNull);
      expect(repository.groupLists, 0);
      expect(find.text('Confirma tu invitación'), findsOneWidget);
      await _tap(tester, find.text('Aceptar invitación'));
      expect(repository.redeemed, code);
      expect(repository.redeemedBy, verifiedUser.uid);
      expect(repository.invitationChecks, 2);
      expect(store.entry, isNull);
      await _show(tester, find.text('Familia de invitación'));
      expect(find.text('Familia de invitación'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await _start(tester, repository, store: store);
      expect(find.byType(JoinGroupPage), findsNothing);
    },
  );

  testWidgets(
    'iPhone: el enlace autoriza Google desde el login y se conserva al volver',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 700);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final repository = _Workspace();
      final code = InvitationCode.generate();
      final PendingInvitationStore store = kIsWeb
          ? const PlatformPendingInvitationStore()
          : _InvitationStore();
      await store.write(null);
      addTearDown(() => store.write(null));
      final auth = FakeAuthRepository();
      final preparations = <(String, String)>[];
      var redirected = false;
      auth.googleAction = (emailHint, allowRedirect) async {
        if (!preparations.contains((code, verifiedUser.email))) {
          throw const AuthFailure(
            'Necesitas una invitación válida para registrarte.',
          );
        }
        expect(emailHint, verifiedUser.email);
        expect(allowRedirect, isTrue);
        expect(jsonDecode((await store.read())!), {'code': code, 'uid': null});
        redirected = true;
      };
      await _start(
        tester,
        repository,
        auth: auth,
        link: _invitationLink(code),
        store: store,
        authorizeRegistration: (code, email) async =>
            preparations.add((code, email)),
      );
      expect(find.text('Iniciar sesión'), findsOneWidget);
      await _tap(tester, find.text('Continuar con Google'));
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(auth.googleRequests, 0);
      await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextFormField)),
        verifiedUser.email,
      );
      await _tap(tester, find.text('Validar invitación para Google'));
      expect(preparations, [(code, verifiedUser.email)]);
      expect(auth.googleRequests, 0);
      await _tap(
        tester,
        find.descendant(
          of: dialog,
          matching: find.text('Continuar con Google'),
        ),
      );
      expect(redirected, isTrue);
      expect(auth.googleRequests, 1);
      expect(repository.checked, isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      final returned = FakeAuthRepository();
      returned.redirectAction = () async => returned.setUser(verifiedUser);
      await _start(tester, repository, auth: returned, store: store);
      expect(find.text('Confirma tu invitación'), findsOneWidget);
      expect(repository.checked, code);
      expect(repository.redeemed, isNull);
      await _tap(tester, find.text('Aceptar invitación'));
      expect(repository.redeemed, code);
      expect(repository.redeemedBy, verifiedUser.uid);
      expect(await store.read(), isNull);
    },
  );

  testWidgets(
    'Google de una cuenta existente conserva el acceso desde una invitación sin reservar cupo',
    (tester) async {
      final repository = _Workspace();
      final code = InvitationCode.generate();
      final auth = FakeAuthRepository();
      auth.googleAction = (email, _) async {
        expect(email, isNull);
        auth.setUser(verifiedUser);
      };
      await _start(
        tester,
        repository,
        auth: auth,
        link: _invitationLink(code),
        authorizeRegistration: (_, _) async =>
            fail('Las cuentas existentes no reservan cupo'),
      );
      await _tap(tester, find.text('Continuar con Google'));
      await _tap(tester, find.text('Ya tengo cuenta'));
      expect(auth.googleRequests, 1);
      expect(repository.checked, code);
      expect(repository.redeemed, isNull);
    },
  );

  testWidgets('un retorno rechazado conserva el enlace y ofrece reintentar', (
    tester,
  ) async {
    final repository = _Workspace();
    final code = InvitationCode.generate();
    final store = _InvitationStore()
      ..entry = jsonEncode({'code': code, 'uid': null});
    final auth = FakeAuthRepository()
      ..redirectAction = () async {
        throw const AuthFailure('Esta invitación fue revocada.');
      }
      ..googleAction = (_, redirect) async => expect(redirect, isFalse);
    await _start(
      tester,
      repository,
      auth: auth,
      store: store,
      authorizeRegistration: (_, _) async {},
    );
    expect(find.text('Esta invitación fue revocada.'), findsOneWidget);
    expect(repository.redeemed, isNull);
    expect(jsonDecode(store.entry!)['code'], code);

    await tester.pumpWidget(const SizedBox.shrink());
    final fresh = _InvitationStore()..failWrites = true;
    auth.redirectAction = null;
    await _start(
      tester,
      repository,
      auth: auth,
      link: _invitationLink(code),
      store: fresh,
      authorizeRegistration: (_, _) async {},
    );
    await _tap(tester, find.text('Continuar con Google'));
    await _tap(tester, find.text('Ya tengo cuenta'));
    expect(auth.googleRequests, 1);
    expect(repository.redeemed, isNull);
  });

  testWidgets('una sesión iniciada revisa el enlace y puede cancelarlo', (
    tester,
  ) async {
    final repository = _Workspace();
    final code = InvitationCode.generate();
    final store = _InvitationStore();
    await _start(tester, repository, link: _invitationLink(code), store: store);
    expect(find.text('Confirma tu invitación'), findsOneWidget);
    expect(find.textContaining(verifiedUser.email), findsOneWidget);
    expect(repository.groupLists, 0);
    expect(repository.redeemed, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await _start(tester, repository, store: store);
    expect(find.text('Confirma tu invitación'), findsOneWidget);
    await _tap(tester, find.text('Cancelar invitación'));
    expect(store.entry, isNull);
    expect(repository.redeemed, isNull);
    expect(find.byType(JoinGroupPage), findsNothing);
    await _show(tester, find.text('Mis grupos'));
    expect(find.text('Mis grupos'), findsOneWidget);
  });

  testWidgets('se puede cancelar antes de iniciar sesión', (tester) async {
    final repository = _Workspace();
    final store = _InvitationStore();
    await _start(
      tester,
      repository,
      auth: FakeAuthRepository(),
      link: _invitationLink(InvitationCode.generate()),
      store: store,
    );
    expect(store.entry, isNotNull);
    await _tap(tester, find.text('Cancelar invitación'));
    expect(store.entry, isNull);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(repository.invitationChecks, 0);
  });

  testWidgets('recibe el enlace nativo inicial y no repite la revisión', (
    tester,
  ) async {
    const channel = MethodChannel('com.toco.intercambios/invitations');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final repository = _Workspace();
    final store = _InvitationStore();
    final auth = FakeAuthRepository();
    final link = _invitationLink(InvitationCode.generate()).toString();
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'takeInitialLink' ? link : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _start(
      tester,
      repository,
      auth: auth,
      store: store,
      loadInitialInvitation: takeInitialNativeInvitation,
    );
    expect(repository.checked, isNull);
    expect(store.entry, isNotNull);
    await tester.enterText(
      find.byType(TextFormField).first,
      'ana@example.test',
    );
    await tester.enterText(find.byType(TextFormField).last, 'clave-ficticia');
    await _tap(tester, find.text('Iniciar sesión'));
    expect(repository.invitationChecks, 1);
    expect(find.text('Confirma tu invitación'), findsOneWidget);

    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall('openLink', link)),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.byType(JoinGroupPage), findsOneWidget);
    expect(repository.invitationChecks, 1);
    final another = InvitationCode.generate();
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('openLink', _invitationLink(another).toString()),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.byType(JoinGroupPage), findsOneWidget);
    expect(repository.invitationChecks, 2);
    expect(repository.checked, another);
    expect(repository.redeemed, isNull);
  });

  testWidgets('cambiar de cuenta bloquea la invitación y un canje en espera', (
    tester,
  ) async {
    final repository = _Workspace();
    final store = _InvitationStore();
    final auth = FakeAuthRepository(initialUser: verifiedUser);
    final code = InvitationCode.generate();
    await _start(
      tester,
      repository,
      auth: auth,
      link: _invitationLink(code),
      store: store,
    );
    repository.checkGate = Completer<void>();
    await tester.tap(find.text('Aceptar invitación'));
    await tester.pump();
    expect(repository.invitationChecks, 2);
    auth.setUser(
      const AuthUser(
        uid: 'cuenta-2',
        email: 'otra@example.test',
        emailVerified: true,
      ),
    );
    repository.checkGate!.complete();
    await tester.pumpAndSettle();
    expect(repository.redeemed, isNull);
    expect(
      find.text('Esta invitación está pendiente en otra cuenta.'),
      findsOneWidget,
    );
    expect(find.text('Aceptar invitación'), findsNothing);
    expect(jsonDecode(store.entry!), {'code': code, 'uid': verifiedUser.uid});
    await _tap(tester, find.text('Cambiar de cuenta'));
    expect(auth.signOutRequests, 1);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    auth.setUser(verifiedUser);
    await tester.pumpAndSettle();
    expect(find.text('Confirma tu invitación'), findsOneWidget);
    expect(repository.redeemed, isNull);
  });

  testWidgets('un enlace mal formado se rechaza sin consultar Firestore', (
    tester,
  ) async {
    final repository = _Workspace();
    final store = _InvitationStore();
    await _start(
      tester,
      repository,
      link: _invitationLink('invalido'),
      store: store,
    );
    expect(find.text('El enlace de invitación no es válido.'), findsOneWidget);
    expect(find.text('Aceptar invitación'), findsNothing);
    expect(store.entry, isNull);
    expect(repository.invitationChecks, 0);
    await _tap(tester, find.text('Cancelar invitación'));
    await _show(tester, find.text('Mis grupos'));
    expect(find.text('Mis grupos'), findsOneWidget);
  });

  for (final error in [
    'Esta invitación ya se utilizó.',
    'Esta invitación fue revocada.',
    'Esta invitación ya venció.',
    'No encontramos esa invitación.',
  ]) {
    testWidgets('rechaza antes de confirmar: $error', (tester) async {
      final repository = _Workspace()..invitationError = error;
      await _start(
        tester,
        repository,
        link: _invitationLink(InvitationCode.generate()),
      );
      expect(find.text(error), findsOneWidget);
      expect(find.text('Aceptar invitación'), findsNothing);
      expect(repository.redeemed, isNull);
    });
  }

  testWidgets('comprueba otra vez la validez al confirmar', (tester) async {
    final repository = _Workspace();
    final store = _InvitationStore();
    await _start(
      tester,
      repository,
      link: _invitationLink(InvitationCode.generate()),
      store: store,
    );
    expect(find.text('Confirma tu invitación'), findsOneWidget);
    repository.invitationError = 'Esta invitación fue revocada.';
    await _tap(tester, find.text('Aceptar invitación'));
    expect(find.text(repository.invitationError!), findsOneWidget);
    expect(repository.invitationChecks, 2);
    expect(repository.redeemed, isNull);
    expect(store.entry, isNotNull);
  });

  testWidgets(
    'genera y revoca códigos y prepara un intercambio sin presupuesto',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 870);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repository = _Workspace()
        ..groups.add(const FamilyGroup('grupo', 'Familia ficticia', ''));
      await _start(tester, repository);
      await _tap(tester, find.text('Familia ficticia'));
      await _tap(tester, find.text('Invitar integrantes'));
      await _tap(tester, find.text('Generar invitación'));
      expect(repository.invites, hasLength(1));
      expect(find.text('Copiar código'), findsOneWidget);
      expect(find.text('Copiar enlace'), findsOneWidget);
      expect(find.text('Compartir'), findsOneWidget);
      await _tap(tester, find.text('Revocar'));
      expect(find.text('Revocada'), findsOneWidget);
      await _tap(tester, find.byType(BackButton));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Crear intercambio'));
      await tester.enterText(
        find.byType(TextFormField).first,
        'Intercambio ficticio',
      );
      await _tap(tester, find.text('Elegir fecha'));
      final datePicker = find.byType(DatePickerDialog);
      final ok = MaterialLocalizations.of(tester.element(datePicker))
          .okButtonLabel;
      await _tap(tester, find.text(ok));
      await _tap(tester, find.text('Guardar intercambio'));
      expect(find.text('Sin presupuesto establecido'), findsOneWidget);
      expect(find.text('En preparación'), findsOneWidget);
      expect(find.text('Abrir inscripciones'), findsNothing);
      expect(find.text('Cerrar inscripciones'), findsNothing);
      expect(repository.exchanges.single.status, ExchangeStatus.draft);
    },
  );

  testWidgets(
    'administrador edita, selecciona personas y cancela un intercambio',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repository = _Workspace()
        ..groups.add(const FamilyGroup('grupo', 'Familia A', ''))
        ..exchanges.add(
          GiftExchange(
            id: 'regalos',
            name: 'Regalo familiar',
            description: '',
            date: GiftExchange.calendarDay(DateTime.now()),
            status: ExchangeStatus.open,
          ),
        );
      const self = ExchangeParticipant(
        sourceId: 'cuenta-1',
        ownerUid: 'cuenta-1',
        displayName: 'Ana Torres',
        kind: ExchangeParticipantKind.account,
      );
      const linked = ExchangeParticipant(
        sourceId: 'persona-1',
        ownerUid: 'cuenta-1',
        displayName: 'Elena García',
        kind: ExchangeParticipantKind.linked,
      );
      const guest = ExchangeParticipant(
        sourceId: 'cuenta-otra',
        ownerUid: 'cuenta-otra',
        displayName: 'Iván Ramos',
        kind: ExchangeParticipantKind.account,
      );
      repository.participation.eligible.addAll([self, linked, guest]);
      await _start(tester, repository);
      await _tap(tester, find.text('Intercambios'));
      await _tap(tester, find.text('Ver detalle'));
      expect(find.text('Sin presupuesto establecido'), findsOneWidget);
      await _tap(tester, find.text('Editar intercambio'));
      await tester.enterText(
        find.byType(TextFormField).first,
        'Regalo actualizado',
      );
      await tester.enterText(find.byType(TextFormField).last, '350,50');
      await _tap(tester, find.text('Guardar cambios'));
      expect(repository.exchanges.single.name, 'Regalo actualizado');
      expect(repository.exchanges.single.budgetCents, 35050);
      expect(find.text(ExchangeBudget.label(35050)), findsOneWidget);

      await _tap(tester, find.text('Seleccionar participantes'));
      expect(find.byType(CheckboxListTile), findsNWidgets(3));
      expect(find.text('Tú'), findsOneWidget);
      await _tap(tester, find.text('Seleccionar a todos'));
      expect(find.text('Participantes seleccionados (3)'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Iván');
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsOneWidget);
      await _tap(tester, find.text('Iván Ramos'));
      expect(find.text('Participantes seleccionados (2)'), findsOneWidget);
      await _tap(tester, find.text('Guardar selección'));
      expect(repository.participation.entries['regalos'], {self.id, linked.id});
      expect(find.text('Participantes registrados (2)'), findsOneWidget);
      await _tap(tester, find.text('Editar gustos de ${linked.displayName}'));
      await tester.enterText(
        find.byType(TextField).first,
        'Le gustan los libros.',
      );
      final ideas = find.byKey(const ValueKey(GiftField.ideas));
      await tester.ensureVisible(ideas);
      await tester.enterText(ideas, 'Una novela.');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Guardar preferencias'));
      expect(
        repository.participation.privateNotes[('regalos', linked.id)]?.ideas,
        'Una novela.',
      );
      expect(find.text('Una novela.'), findsNothing);

      await _tap(tester, find.text('Seleccionar participantes'));
      expect(find.text('Participantes seleccionados (2)'), findsOneWidget);
      await _tap(tester, find.text('Ana Torres'));
      await _tap(tester, find.text('Guardar selección'));
      expect(repository.participation.entries['regalos'], {linked.id});

      await _tap(tester, find.text('Cancelar intercambio'));
      await _tap(tester, find.text('Volver'));
      expect(repository.exchanges.single.status, ExchangeStatus.open);
      await _tap(tester, find.text('Cancelar intercambio'));
      await _tap(tester, find.text('Confirmar cancelación'));
      expect(repository.exchanges.single.status, ExchangeStatus.canceled);
      expect(find.text('Cancelado'), findsOneWidget);
      expect(find.text('Seleccionar participantes'), findsNothing);
      expect(find.text('Editar intercambio'), findsNothing);
    },
  );

  testWidgets(
    'un integrante consulta el detalle y solo edita sus preferencias',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repository = _Workspace(role: GroupRole.member)
        ..groups.add(const FamilyGroup('grupo', 'Familia A', ''))
        ..exchanges.add(
          GiftExchange(
            id: 'regalos',
            name: 'Regalo familiar',
            description: '',
            date: GiftExchange.calendarDay(DateTime.now()),
            status: ExchangeStatus.closed,
          ),
        );
      const self = ExchangeParticipant(
        sourceId: 'cuenta-1',
        ownerUid: 'cuenta-1',
        displayName: 'Ana Torres',
        kind: ExchangeParticipantKind.account,
      );
      const other = ExchangeParticipant(
        sourceId: 'persona-ajena',
        ownerUid: 'cuenta-2',
        displayName: 'Otra persona',
        kind: ExchangeParticipantKind.linked,
      );
      repository.participation.eligible.addAll([self, other]);
      repository.participation.entries['regalos'] = {self.id, other.id};
      repository.participation.privateNotes[('regalos', other.id)] =
          const GiftPreferences(ideas: 'Solo para cuenta 2');
      await _start(tester, repository);
      await _tap(
        tester,
        find.descendant(
          of: find.byType(HomeGroupCard),
          matching: find.text('Familia A'),
        ),
      );
      expect(find.text('Crear intercambio'), findsNothing);
      await _tap(tester, find.text('Ver detalle'));
      expect(find.text('Participantes registrados (2)'), findsOneWidget);
      expect(find.text('Otra persona'), findsOneWidget);
      expect(find.text('Seleccionar participantes'), findsNothing);
      expect(find.text('Editar intercambio'), findsNothing);
      expect(find.text('Cancelar intercambio'), findsNothing);
      expect(find.text('Restricciones'), findsNothing);
      expect(find.text('Gustos y preferencias'), findsOneWidget);
      await _tap(tester, find.text('Gustos y preferencias'));
      expect(find.text('Solo para cuenta 2'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'Jardinería');
      await _tap(tester, find.text('Guardar preferencias'));
      expect(
        repository.participation.privateNotes[('regalos', self.id)]?.likes,
        'Jardinería',
      );
    },
  );

  testWidgets('la navegación directa a restricciones comprueba el rol', (
    tester,
  ) async {
    final workspace = _Workspace(role: GroupRole.member);
    await tester.pumpWidget(
      MaterialApp(
        home: ExchangeRestrictionsPage(
          repository: workspace,
          groupId: 'grupo',
          exchangeId: 'regalos',
          uid: 'cuenta-1',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('no tiene permiso'), findsOneWidget);
    expect(find.text('Agregar restricción'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'el propietario confirma cambios de rol y consulta por separado',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repository = _Workspace()
        ..groups.add(const FamilyGroup('grupo', 'Familia A', ''))
        ..otherMembers.add(
          const GroupMember('integrante', 'María López', GroupRole.member),
        );
      await tester.pumpWidget(
        MaterialApp(
          home: GroupDetailsPage(
            repository: repository,
            groupId: 'grupo',
            user: const AuthUser(
              uid: 'cuenta-1',
              displayName: 'Ana Torres',
              email: 'ana@example.test',
              emailVerified: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final menu = find.byTooltip('Administrar permisos de María López');
      expect(
        find.byTooltip('Administrar permisos de Ana Torres'),
        findsNothing,
      );
      Future<void> change(String action) async {
        await _tap(tester, menu);
        await _tap(tester, find.text(action));
        await _tap(tester, find.text('Confirmar'));
      }

      await change('Designar administrador');
      expect(repository.otherMembers.single.role, GroupRole.admin);
      expect(repository.otherMembers.single.canRevealDraw, isFalse);
      await change('Autorizar consulta de asignaciones');
      expect(repository.otherMembers.single.canRevealDraw, isTrue);
      await change('Retirar consulta de asignaciones');
      expect(repository.otherMembers.single.role, GroupRole.admin);
      expect(repository.otherMembers.single.canRevealDraw, isFalse);
      await change('Retirar administración');
      expect(repository.otherMembers.single.role, GroupRole.member);
    },
  );

  testWidgets(
    'un administrador autorizado ve la consulta y las restricciones finalizadas son de solo lectura',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1024);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repository =
          _Workspace(
              role: GroupRole.admin,
              adminWithPermission: true,
              drawResults: _DrawResults(),
            )
            ..groups.add(const FamilyGroup('grupo', 'Familia A', ''))
            ..exchanges.add(
              GiftExchange(
                id: 'regalos',
                name: 'Intercambio familiar',
                description: '',
                date: DateTime.utc(2026, 12, 25),
                status: ExchangeStatus.drawn,
              ),
            );
      repository.participation.restrictions['regalos'] = {
        (giverId: 'a', recipientId: 'b'),
      };
      await tester.pumpWidget(
        MaterialApp(
          home: ExchangeDetailsPage(
            repository: repository,
            groupId: 'grupo',
            exchangeId: 'regalos',
            uid: 'cuenta-1',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('¿Quién le dará a quién?'), findsOneWidget);
      await _tap(tester, find.text('Restricciones'));
      expect(find.text('Consulta de solo lectura.'), findsOneWidget);
      expect(find.text('No puede regalar a'), findsOneWidget);
      expect(find.text('Agregar restricción'), findsNothing);
      expect(find.byTooltip('Editar restricción'), findsNothing);
      expect(find.byTooltip('Eliminar restricción'), findsNothing);
    },
  );

  testWidgets('revoca un gusto sorteado sin cambiar el texto guardado', (
    tester,
  ) async {
    const person = ExchangeParticipant(
      sourceId: 'cuenta-1',
      ownerUid: 'cuenta-1',
      displayName: 'Ana Torres',
      kind: ExchangeParticipantKind.account,
    );
    const original = '  Jardinería  ';
    final repository = _Participation()
      ..privateNotes[('regalos', person.id)] = const GiftPreferences(
        likes: original,
        shared: {GiftField.likes},
      );
    await tester.pumpWidget(
      MaterialApp(
        home: GiftPreferencesPage(
          repository: repository,
          groupId: 'grupo',
          exchangeId: 'regalos',
          person: person,
          editable: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    await _tap(tester, find.text('Compartir gustos'));
    await _tap(tester, find.text('Guardar preferencias'));
    final saved = repository.privateNotes[('regalos', person.id)]!;
    expect(saved.likes, original);
    expect(saved.shared, isEmpty);
  });

  testWidgets(
    'el administrador guarda restricciones y simula sin publicar resultados',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 1050);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repository = _Workspace()
        ..groups.add(const FamilyGroup('grupo', 'Familia A', ''))
        ..exchanges.add(
          GiftExchange(
            id: 'regalos',
            name: 'Regalo familiar',
            description: '',
            date: GiftExchange.calendarDay(DateTime.now()),
            status: ExchangeStatus.closed,
            budgetCents: 25000,
          ),
        );
      const member = ExchangeParticipant(
        sourceId: 'cuenta-1',
        ownerUid: 'cuenta-1',
        displayName: 'Ana Torres',
        kind: ExchangeParticipantKind.account,
      );
      const linked = ExchangeParticipant(
        sourceId: 'persona-1',
        ownerUid: 'cuenta-1',
        displayName: 'Elena García',
        kind: ExchangeParticipantKind.linked,
      );
      repository.participation.eligible.addAll([member, linked]);
      repository.participation.entries['regalos'] = {member.id, linked.id};
      await _start(tester, repository);
      await _tap(tester, find.text('Intercambios'));
      await _tap(tester, find.text('Ver detalle'));
      await _tap(tester, find.text('Restricciones'));
      expect(find.text('Sin restricciones'), findsOneWidget);
      await _tap(tester, find.text('Agregar restricción'));
      await _tap(tester, find.byType(DropdownButtonFormField<String>).first);
      await _tap(tester, find.text('Ana Torres').last);
      await _tap(tester, find.byType(DropdownButtonFormField<String>).last);
      await _tap(tester, find.text('Elena García').last);
      await _tap(tester, find.text('Aplicar en ambos sentidos'));
      await _tap(tester, find.text('Guardar restricción'));
      expect(repository.participation.restrictions['regalos'], {
        (giverId: member.id, recipientId: linked.id),
        (giverId: linked.id, recipientId: member.id),
      });
      expect(find.text('Reintentar'), findsNothing);
      await _show(tester, find.text('No pueden regalarse entre sí'));
      await _tap(tester, find.byTooltip('Editar restricción'));
      await _tap(tester, find.text('Aplicar en ambos sentidos'));
      await _tap(tester, find.text('Guardar restricción'));
      expect(repository.participation.restrictions['regalos'], hasLength(1));
      await _tap(tester, find.byTooltip('Editar restricción'));
      await _tap(tester, find.text('Aplicar en ambos sentidos'));
      await _tap(tester, find.text('Guardar restricción'));
      await _tap(tester, find.byType(BackButton));
      expect(find.text('Participantes registrados (2)'), findsOneWidget);
      expect(find.text('No pueden regalarse entre sí'), findsNothing);

      await _tap(tester, find.text('Realizar sorteo'));
      expect(find.text('Participantes elegibles: 2'), findsOneWidget);
      expect(find.text('Restricciones aplicables: 2'), findsOneWidget);
      expect(find.text(ExchangeBudget.label(25000)).last, findsOneWidget);
      await _tap(tester, find.text('Confirmar simulación'));
      expect(find.textContaining('No hay una asignación'), findsOneWidget);
      await _tap(tester, find.text('Restricciones'));
      await _tap(tester, find.byTooltip('Eliminar restricción'));
      await _tap(tester, find.text('Eliminar restricción'));
      expect(repository.participation.restrictions['regalos'], isEmpty);
      expect(find.text('Sin restricciones'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
      await _tap(tester, find.byType(BackButton));
      await _tap(tester, find.text('Realizar sorteo'));
      expect(find.text('Restricciones aplicables: 0'), findsOneWidget);
      await _tap(tester, find.text('Confirmar simulación'));
      expect(
        find.textContaining('La simulación encontró una asignación válida'),
        findsOneWidget,
      );
      expect(repository.exchanges.single.status, ExchangeStatus.closed);
    },
  );

  testWidgets('publica en el servidor y abre solo el regalo de la cuenta', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 1050);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final service = _DrawResults();
    final repository = _Workspace(drawResults: service)
      ..groups.add(const FamilyGroup('grupo', 'Familia A', ''))
      ..exchanges.add(
        GiftExchange(
          id: 'regalos',
          name: 'Regalo familiar',
          description: '',
          date: GiftExchange.calendarDay(DateTime.now()),
          status: ExchangeStatus.closed,
        ),
      );
    service.onPublish = () => repository._setStatus(
      repository.exchanges.single,
      ExchangeStatus.drawn,
    );
    repository.participation.eligible.addAll(const [
      ExchangeParticipant(
        sourceId: 'cuenta-1',
        ownerUid: 'cuenta-1',
        displayName: 'Ana Torres',
        kind: ExchangeParticipantKind.account,
      ),
      ExchangeParticipant(
        sourceId: 'persona-2',
        ownerUid: 'cuenta-2',
        displayName: 'Elena García',
        kind: ExchangeParticipantKind.linked,
      ),
    ]);
    repository.participation.entries['regalos'] = {
      'account_cuenta-1',
      'linked_persona-2',
    };
    await _start(tester, repository);
    await _tap(tester, find.text('Intercambios'));
    await _tap(tester, find.text('Ver detalle'));
    await _tap(tester, find.text('Realizar sorteo'));
    expect(find.text('Participantes elegibles: 2'), findsOneWidget);
    await _tap(tester, find.text('Confirmar sorteo'));
    expect(service.publications, 1);
    expect(find.text('¡El sorteo está listo!'), findsOneWidget);
    await _tap(tester, find.text('Volver al intercambio'));
    expect(service.personalRequests, isEmpty);
    expect(find.text('Destino privado'), findsNothing);
    expect(find.text('Realizar sorteo'), findsNothing);
    expect(find.text('¿Quién le dará a quién?'), findsOneWidget);
    expect(find.text('Abrir'), findsOneWidget);
    await _tap(tester, find.text('Abrir'));
    expect(find.text('Destino privado'), findsNothing);
    expect(service.personalRequests, isEmpty);
    await _tap(tester, find.text('Abrir mi papelito'));
    expect(service.personalRequests, ['account_cuenta-1']);
    expect(find.text('Destino privado'), findsOneWidget);
    expect(find.text('Libros de historia'), findsNothing);
    expect(find.text(ExchangeBudget.label(45000)), findsOneWidget);
    await _tap(tester, find.text('Ver sus gustos'));
    expect(find.text('Libros de historia'), findsOneWidget);
    expect(find.text('Cocinar'), findsOneWidget);
    await _tap(tester, find.text('Ocultar papelito'));
    expect(find.text('Destino privado'), findsNothing);
    service.hasPreferences = false;
    expect(find.text('Repetir animación'), findsNothing);
    await _tap(tester, find.text('Abrir mi papelito'));
    await _tap(tester, find.text('Ver sus gustos'));
    expect(
      find.text('Todavía no ha compartido sus preferencias'),
      findsOneWidget,
    );
    expect(service.publications, 1);
    expect(find.text('Destino privado'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Destino privado'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets(
    'la consulta administrativa abre censurada y descarta respuestas obsoletas',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final service = _DrawResults();
      final grants = StreamController<GroupAccess?>();
      addTearDown(grants.close);
      const authorized = (role: GroupRole.admin, canRevealDraw: true);
      await tester.pumpWidget(
        MaterialApp(
          home: AdministrativeDrawPage(
            repository: service,
            access: grants.stream,
            groupId: 'grupo',
            exchangeId: 'regalos',
          ),
        ),
      );
      grants.add(authorized);
      await tester.pumpAndSettle();
      final eye = find.byTooltip('Revelar resultado de Ana Torres');
      final second = find.byTooltip('Revelar resultado de Elena García');
      expect(find.text('Verificar mi identidad'), findsNothing);
      expect(find.text('••••••••'), findsNWidgets(2));
      expect(service.reveals, isEmpty);
      service.revealGates['account_cuenta-1'] = Completer<void>();
      await _tap(tester, eye);
      await _tap(tester, second);
      expect(find.text('Le regala a Persona destino B'), findsOneWidget);
      service.revealGates['account_cuenta-1']!.complete();
      service.revealGates.clear();
      await tester.pumpAndSettle();
      expect(find.text('Le regala a Persona destino A'), findsNothing);
      await _tap(tester, eye);
      expect(find.text('Le regala a Persona destino A'), findsOneWidget);
      expect(find.text('Le regala a Persona destino B'), findsNothing);
      await _tap(tester, find.byTooltip('Ocultar resultado de Ana Torres'));
      expect(find.text('••••••••'), findsNWidgets(2));

      await _tap(tester, second);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Le regala a Persona destino B'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _tap(tester, second);
      grants.add((role: GroupRole.admin, canRevealDraw: false));
      await tester.pumpAndSettle();
      expect(find.text('Le regala a Persona destino B'), findsNothing);
      expect(find.text('Verificar mi identidad'), findsNothing);
      expect(find.textContaining('no tiene permiso'), findsOneWidget);
      expect(find.text('Revelar todas las asignaciones'), findsNothing);
    },
  );

  testWidgets(
    'dos sesiones reflejan cambios y el propietario confirma la pérdida de papelitos',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1300, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final draw = _DrawResults();
      final workspace = _LiveWorkspace(drawResults: draw)
        ..groups.add(
          const FamilyGroup('grupo', 'Familia A', '', ownerUid: 'cuenta-1'),
        );
      addTearDown(workspace.changes.close);
      final first = AuthController(
        FakeAuthRepository(
          initialUser: const AuthUser(
            uid: 'cuenta-1',
            displayName: 'Ana',
            email: 'ana@example.test',
            emailVerified: true,
          ),
        ),
      );
      final second = AuthController(
        FakeAuthRepository(
          initialUser: const AuthUser(
            uid: 'cuenta-2',
            displayName: 'Miguel',
            email: 'miguel@example.test',
            emailVerified: true,
          ),
        ),
      );
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Widget session(AuthController controller) => ListenableBuilder(
        listenable: controller,
        builder: (_, _) => controller.user == null
            ? const SizedBox()
            : DashboardPage(controller: controller, repository: workspace),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Row(
            children: [
              Expanded(child: session(first)),
              Expanded(child: session(second)),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tabs = find.text('Intercambios');
      await _tap(tester, tabs.first);
      await _tap(tester, tabs.last);
      expect(find.text('Aún no tienes intercambios.'), findsNWidgets(2));

      workspace.exchanges.add(
        GiftExchange(
          id: 'nuevo',
          name: 'Intercambio reactivo',
          description: '',
          status: ExchangeStatus.drawn,
          date: DateTime.utc(2027, 12, 24),
        ),
      );
      workspace.changes.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Intercambio reactivo'), findsNWidgets(2));
      expect(find.text('Destino privado'), findsNothing);

      final ownerArea = find.byType(DashboardPage).first;
      final paper = find.descendant(
        of: ownerArea,
        matching: find.text('Abrir'),
      );
      await _tap(tester, paper);
      expect(find.text('Abrir mi papelito'), findsOneWidget);
      expect(draw.personalRequests, isEmpty);
      await _tap(tester, find.byType(BackButton));

      expect(find.text('Eliminar intercambio'), findsNothing);
      final detail = find.descendant(
        of: ownerArea,
        matching: find.text('Ver detalle'),
      );
      await _tap(tester, detail);
      await _tap(tester, find.text('Eliminar intercambio'));
      expect(
        find.textContaining('Se perderán todas sus asignaciones'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Eliminar definitivamente'),
            )
            .onPressed,
        isNull,
      );
      await _tap(
        tester,
        find.text('Entiendo que se perderán las asignaciones'),
      );
      workspace.interruptNextDeletion = true;
      await _tap(tester, find.text('Eliminar definitivamente'));
      expect(find.text('Se interrumpió la limpieza.'), findsOneWidget);
      await _tap(tester, find.text('Volver'));
      await _tap(tester, find.byType(BackButton));
      expect(find.text('Eliminación pendiente'), findsOneWidget);
      expect(find.text('Reanudar eliminación'), findsNothing);
      expect(find.text('Abrir'), findsNothing);
      await _tap(
        tester,
        find.descendant(of: ownerArea, matching: find.text('Ver detalle')),
      );
      await _tap(tester, find.text('Reanudar eliminación'));
      await _tap(tester, find.text('Continuar eliminación'));
      expect(find.text('Intercambio reactivo'), findsNothing);
    },
  );

  testWidgets(
    'la lista se mantiene uniforme y solo los administradores consultan gustos desde cada fila',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(860, 1090);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final service = _DrawResults();
      for (final role in [GroupRole.member, GroupRole.admin]) {
        final repo = _Workspace(role: role, drawResults: service)
          ..groups.add(const FamilyGroup('grupo', 'Familia', ''))
          ..exchanges.add(
            GiftExchange(
              id: 'intercambio',
              name: 'Sorteado',
              description: '',
              date: DateTime.utc(2027),
              status: ExchangeStatus.drawn,
            ),
          );
        const own = ExchangeParticipant(
          sourceId: 'cuenta-1',
          ownerUid: 'cuenta-1',
          displayName: 'Ana',
          kind: ExchangeParticipantKind.account,
        );
        const other = ExchangeParticipant(
          sourceId: 'cuenta-2',
          ownerUid: 'cuenta-2',
          displayName: 'Miguel',
          kind: ExchangeParticipantKind.account,
        );
        repo.participation.eligible.addAll([own, other]);
        repo.participation.entries['intercambio'] = {own.id, other.id};
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(role),
            home: ExchangeDetailsPage(
              repository: repo,
              groupId: 'grupo',
              exchangeId: 'intercambio',
              uid: 'cuenta-1',
            ),
          ),
        );
        await tester.pumpAndSettle();
        final ownRow = find.byKey(ValueKey(own.id));
        final otherRow = find.byKey(ValueKey(other.id));
        expect(
          find.descendant(
            of: ownRow,
            matching: find.byIcon(Icons.favorite_border),
          ),
          role.canManage ? findsOneWidget : findsNothing,
        );
        expect(
          find.descendant(
            of: otherRow,
            matching: find.byIcon(Icons.favorite_border),
          ),
          role.canManage ? findsOneWidget : findsNothing,
        );
        expect(
          find.descendant(
            of: ownRow,
            matching: find.text('Gustos y preferencias'),
          ),
          findsNothing,
        );
        expect(find.text('Destino privado'), findsNothing);
        expect(service.personalRequests, isEmpty);
        expect(
          find.text('Tus preferencias en este intercambio'),
          findsOneWidget,
        );
      }
    },
  );

  testWidgets(
    'los accesos compactos conservan altura y desplazan papelitos a 320 px al 200 %',
    (tester) async {
      final names = [
        (id: 'account_a', name: 'Ana Torres'),
        (id: 'linked_a', name: 'Marta Fernández de los Ángeles Robles'),
        (id: 'linked_b', name: 'Luis Mendoza'),
        (id: 'linked_c', name: 'Eva Rivera'),
      ];
      DrawGiver? opened;
      Widget rail(List<DrawGiver> gifts) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: MediaQuery(
                data: const MediaQueryData(
                  textScaler: TextScaler.linear(2),
                  disableAnimations: true,
                ),
                child: SecretPaperAccess(
                  givers: gifts,
                  onOpen: (person) => opened = person,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(rail(names.take(1).toList()));
      final height = tester.getSize(find.byType(SecretPaperAccess)).height;
      expect(find.byTooltip('Ver más papelitos'), findsNothing);
      await tester.tap(find.text('Abrir'));
      expect(opened, names.first);
      opened = null;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(opened, names.first);
      await tester.pumpWidget(rail(names));
      expect(tester.getSize(find.byType(SecretPaperAccess)).height, height);
      await _tap(tester, find.byTooltip('Ver más papelitos'));
      final positions = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(SecretPaperAccess),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      expect(positions.pixels, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'capturar una edad válida activa compartir y escribir de nuevo respeta el interruptor',
    (tester) async {
      ProfileChanges? submitted;
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileSectionPage(
            section: ProfileSection.identity,
            details: const PersonalDetails(),
            name: 'Ana',
            dependent: false,
            save: (changes) async => submitted = changes,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey(ProfileField.age));
      final sharing = find.widgetWithText(SwitchListTile, 'Compartir edad');
      expect(tester.widget<SwitchListTile>(sharing).value, isFalse);
      await tester.ensureVisible(field);
      await tester.enterText(field, '121');
      await tester.pump();
      expect(tester.widget<SwitchListTile>(sharing).value, isFalse);
      await tester.enterText(field, '11');
      await tester.pump();
      expect(tester.widget<SwitchListTile>(sharing).value, isTrue);
      await _tap(tester, sharing);
      expect(tester.widget<SwitchListTile>(sharing).value, isFalse);
      await tester.ensureVisible(field);
      await tester.enterText(field, '');
      await tester.enterText(field, '12');
      await tester.pump();
      expect(tester.widget<SwitchListTile>(sharing).value, isFalse);
      await _tap(tester, find.text('Guardar cambios'));
      expect(submitted?.visibility[ProfileField.age], isFalse);
      expect(submitted?.values[ProfileField.age], 12);
    },
  );

  testWidgets('móvil a 200 % muestra navegación y controles sin desbordarse', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 530);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const longName = 'María de los Ángeles Guadalupe Fernández de la Vega';
    await _start(
      tester,
      _Workspace(),
      auth: FakeAuthRepository(
        initialUser: const AuthUser(
          uid: 'cuenta-1',
          email: 'ana@example.test',
          emailVerified: true,
          displayName: longName,
        ),
      ),
    );
    expect(
      tester
          .widget<NavigationBar>(find.byType(NavigationBar))
          .animationDuration,
      Duration.zero,
    );
    expect(find.text('¡Hola, $longName!'), findsOneWidget);
    final navigation = find.byType(NavigationBar);
    for (final label in ['Inicio', 'Intercambios', 'Perfil']) {
      final destination = find.descendant(
        of: navigation,
        matching: find.text(label),
      );
      expect(destination.hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await _tap(tester, find.text('Crear grupo'));
    expect(find.text('Nombre del grupo'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('Unirme a un grupo'));
    expect(find.byType(JoinGroupPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, find.byType(BackButton));
    await _tap(
      tester,
      find.descendant(of: navigation, matching: find.text('Intercambios')),
    );
    final title = find.text('Mis intercambios');
    expect(
      tester.widget<Text>(title).style,
      Theme.of(tester.element(title)).textTheme.titleLarge,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inicio muestra datos reales, actualiza y abre el intercambio', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 950);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final today = GiftExchange.calendarDay(DateTime.now());
    final date = today.add(const Duration(days: 6));
    final repository = _Workspace(role: GroupRole.admin)
      ..groups.add(
        const FamilyGroup('familia', 'Familia A', 'Intercambios en casa'),
      )
      ..exchanges.addAll([
        GiftExchange(
          id: 'vigente',
          name: 'Regalos de invierno',
          description: '',
          date: date,
          status: ExchangeStatus.open,
          budgetCents: 48000,
        ),
        GiftExchange(
          id: 'borrador',
          name: 'Intercambio anterior',
          description: '',
          date: date,
          status: ExchangeStatus.draft,
        ),
      ]);
    await _start(tester, repository);
    final group = find.byType(HomeGroupCard);
    final exchange = find.byType(HomeExchangeCard);
    expect(
      find.descendant(of: group, matching: find.text('Administrador')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: group, matching: find.text('Intercambios en casa')),
      findsOneWidget,
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Intercambio anterior'), findsOneWidget);
    expect(find.text('Faltan 6 días'), findsNWidgets(2));
    expect(find.text('En preparación'), findsNWidgets(2));
    expect(find.text(ExchangeBudget.label(48000)), findsOneWidget);
    final locales = MaterialLocalizations.of(tester.element(exchange.first));
    final todayLabel = locales.formatFullDate(today);
    expect(
      find.text(todayLabel[0].toUpperCase() + todayLabel.substring(1)),
      findsOneWidget,
    );
    expect(find.text(locales.formatFullDate(date)), findsNWidgets(2));
    final previousLoads = repository.groupLists;
    await _tap(tester, find.byTooltip('Actualizar grupos e intercambios'));
    expect(repository.groupLists, previousLoads + 1);
    await _tap(tester, find.text('Regalos de invierno'));
    expect(find.text('Participantes registrados (0)'), findsOneWidget);
  });

  testWidgets('el menú principal flota, se cierra y navega sin mover Inicio', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final auth = FakeAuthRepository(initialUser: verifiedUser);
    await _start(tester, _Workspace(dependents: _Dependents()), auth: auth);
    final menu = find.byTooltip('Menú principal');
    final greeting = find.text('¡Hola, Ana Torres!', skipOffstage: false);
    final groups = find.text('Mis grupos', skipOffstage: false);
    final greetingBefore = tester.getRect(greeting);
    final groupsBefore = tester.getRect(groups);
    expect(find.text('Mi perfil'), findsNothing);

    await _tap(tester, menu);
    expect(find.text('Personas a mi cargo'), findsOneWidget);
    expect(find.text('Mi perfil'), findsOneWidget);
    expect(find.text('Cerrar sesión'), findsOneWidget);
    expect(tester.getRect(greeting), greetingBefore);
    expect(tester.getRect(groups), groupsBefore);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Personas a mi cargo'), findsNothing);

    await _tap(tester, menu);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Personas a mi cargo'), findsNothing);

    await _tap(tester, menu);
    await _tap(tester, find.text('Personas a mi cargo'));
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('Perfiles que administras'), findsOneWidget);
    expect(
      tester
          .widget<TocoSectionTitle>(
            find.widgetWithText(TocoSectionTitle, 'Personas registradas'),
          )
          .count,
      0,
    );
    expect(find.text('Aún no has registrado personas.'), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    expect(tester.getRect(groups), groupsBefore);

    await _tap(tester, menu);
    await _tap(tester, find.text('Mi perfil'));
    expect(find.text(verifiedUser.email), findsOneWidget);
    expect(find.text('Personas a mi cargo'), findsNothing);
    expect(find.text('Agregar persona'), findsNothing);
    await _tap(tester, find.text('Inicio'));
    await _tap(tester, menu);
    await _tap(tester, find.text('Cerrar sesión'));
    expect(auth.signOutRequests, 1);
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('Personas a mi cargo registra, edita, vincula y desactiva', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final dependents = _Dependents();
    final workspace = _Workspace(dependents: dependents)
      ..groups.addAll([
        const FamilyGroup('grupo-a', 'Familia A', ''),
        const FamilyGroup('grupo-b', 'Familia B', ''),
      ]);
    await _start(tester, workspace);
    await _tap(tester, find.byTooltip('Menú principal'));
    await _tap(tester, find.text('Personas a mi cargo'));
    await _tap(tester, find.text('Agregar persona'));
    expect(find.text('Que nadie se quede fuera'), findsOneWidget);
    expect(find.textContaining('La edad es opcional.'), findsOneWidget);
    await _tap(tester, find.text('Registrar persona'));
    expect(find.text('Escribe el nombre.'), findsOneWidget);
    expect(dependents.creates, 0);
    await tester.enterText(find.byType(TextFormField).first, 'Luz');
    await tester.enterText(find.byType(TextFormField).last, '-1');
    await _tap(tester, find.text('Registrar persona'));
    expect(find.text('Escribe una edad entera entre 0 y 120.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, '');
    await _tap(tester, find.text('Registrar persona'));
    expect(dependents.profiles.values.single.age, isNull);
    expect(
      tester
          .widget<TocoSectionTitle>(
            find.widgetWithText(TocoSectionTitle, 'Personas registradas'),
          )
          .count,
      1,
    );
    expect(find.text('Perfil activo'), findsOneWidget);
    expect(find.text('Editar perfil'), findsNothing);
    final edit = find.widgetWithIcon(IconButton, Icons.edit_outlined);
    expect(tester.widget<IconButton>(edit).tooltip, 'Editar perfil de Luz');
    await _tap(tester, edit);
    await tester.enterText(find.byType(TextFormField).first, 'Luz María');
    await tester.enterText(find.byKey(const ValueKey(ProfileField.age)), '68');
    await _tap(tester, find.text('Guardar cambios'));
    expect(find.text('Luz María'), findsOneWidget);
    expect(find.text('68 años'), findsOneWidget);

    await _tap(tester, find.byTooltip('Acciones de Luz María'));
    await _tap(tester, find.text('Grupos vinculados'));
    await _tap(tester, find.text('Vincular a este grupo').first);
    await _tap(tester, find.text('Vincular a este grupo'));
    expect(find.text('Vinculado'), findsNWidgets(2));
    expect(dependents.links.values.single, {'grupo-a', 'grupo-b'});
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('Familia A'));
    expect(find.text('Integrantes'), findsOneWidget);
    expect(find.text('Luz María'), findsOneWidget);
    expect(find.text('68 años'), findsNothing);
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.byTooltip('Menú principal'));
    await _tap(tester, find.text('Personas a mi cargo'));
    await _tap(tester, find.byTooltip('Acciones de Luz María'));
    await _tap(tester, find.text('Desactivar perfil'));
    await _tap(tester, find.text('Cancelar'));
    expect(dependents.profiles.values.single.active, isTrue);
    await _tap(tester, find.byTooltip('Acciones de Luz María'));
    await _tap(tester, find.text('Desactivar perfil'));
    await _tap(tester, find.text('Desactivar'));
    expect(find.text('Perfil desactivado'), findsOneWidget);
    expect(find.byTooltip('Acciones de Luz María'), findsNothing);
    expect(find.text('Editar perfil'), findsNothing);
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('Familia A'));
    expect(find.text('1 persona activa'), findsOneWidget);
    expect(find.text('Luz María'), findsNothing);
  });

  testWidgets(
    'Personas a mi cargo permite reintentar y usar el formulario al 200 %',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final dependents = _Dependents()
        ..readsToFail = 1
        ..createGate = Completer<void>();
      await _start(tester, _Workspace(dependents: dependents));
      await _tap(tester, find.text('Perfil'));
      expect(find.text('Personas a mi cargo'), findsNothing);
      expect(find.text('Agregar persona'), findsNothing);
      await _tap(tester, find.text('Inicio'));
      await _tap(tester, find.byTooltip('Menú principal'));
      await _tap(tester, find.text('Personas a mi cargo'));
      final failure = find.text('No se pudo consultar Personas a mi cargo.');
      if (failure.evaluate().isEmpty) {
        await tester.scrollUntilVisible(failure, 100);
      }
      expect(failure, findsOneWidget);
      await _tap(tester, find.text('Reintentar'));
      await _tap(tester, find.text('Agregar persona'));
      final name = find.widgetWithText(TextFormField, 'Nombre');
      if (name.evaluate().isEmpty) {
        await tester.scrollUntilVisible(name, 100);
      }
      await tester.ensureVisible(name);
      await tester.enterText(name, 'Luz María de la Esperanza');
      final submit = find.widgetWithText(FilledButton, 'Registrar persona');
      if (submit.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          submit,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pump();
      await tester.tap(submit);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      expect(dependents.creates, 1);
      dependents.createGate!.complete();
      await tester.pumpAndSettle();
      final actions = find.byTooltip('Acciones de Luz María de la Esperanza');
      await _tap(tester, actions);
      expect(find.text('Editar perfil'), findsNothing);
      final menuRect = tester.getRect(find.text('Desactivar perfil'));
      expect(menuRect.left, greaterThanOrEqualTo(0));
      expect(menuRect.right, lessThanOrEqualTo(320));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final edit = find.widgetWithIcon(IconButton, Icons.edit_outlined);
      await _show(tester, edit);
      expect(
        tester.widget<IconButton>(edit).tooltip,
        'Editar perfil de Luz María de la Esperanza',
      );
      expect(tester.getRect(edit).left, greaterThanOrEqualTo(0));
      expect(tester.getRect(edit).right, lessThanOrEqualTo(320));
      expect(tester.getSize(edit).width, greaterThanOrEqualTo(48));
      final pencil = find.descendant(
        of: edit,
        matching: find.byIcon(Icons.edit_outlined),
      );
      Focus.of(tester.element(pencil)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.text('Editar perfil de Luz María de la Esperanza'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'el lápiz guarda el perfil completo y conserva privacidad y vínculos',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 780);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const id = 'persona-existente';
      final dependents = _Dependents()
        ..profiles[id] = const DependentProfile(
          id: id,
          displayName: 'Luz',
          active: true,
        )
        ..details[id] = const PersonalDetails(
          values: {ProfileField.likes: 'Dato privado'},
          visibilitySet: {ProfileField.likes},
        )
        ..links[id] = {'grupo-a'};
      await _start(tester, _Workspace(dependents: dependents));
      await _tap(tester, find.byTooltip('Menú principal'));
      await _tap(tester, find.text('Personas a mi cargo'));
      expect(find.text('Gustos y privacidad'), findsNothing);
      await _tap(tester, find.byTooltip('Editar perfil de Luz'));
      expect(find.text('Editar perfil de Luz'), findsOneWidget);
      expect(find.text('Sobre mí'), findsNothing);
      await _show(tester, find.byKey(const ValueKey(ProfileField.age)));
      expect(find.byKey(const ValueKey(ProfileField.age)), findsOneWidget);

      Future<void> enter(ProfileField field, String value) async {
        final input = find.byKey(ValueKey(field));
        await _show(tester, input);
        await tester.enterText(input, value);
        await tester.pumpAndSettle();
      }

      SwitchListTile sharing(String label) => tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Compartir $label'),
      );

      final name = find.widgetWithText(TextFormField, 'Nombre');
      await _show(tester, name);
      await tester.enterText(name, 'Luz María');
      await enter(ProfileField.age, '9');
      expect(sharing('edad').value, isTrue);
      await _tap(tester, find.text('Compartir edad'));
      await enter(ProfileField.age, '');
      await enter(ProfileField.age, '10');
      expect(sharing('edad').value, isFalse);
      await _tap(tester, find.text('Estrella'));
      await enter(ProfileField.about, 'Le gusta crear.');
      await _tap(tester, find.text('Gustos y pasatiempos'));
      await enter(ProfileField.likes, 'Interés privado actualizado');
      expect(sharing('gustos').value, isFalse);
      await enter(ProfileField.hobbies, 'Pintar');
      expect(sharing('pasatiempos').value, isTrue);
      await _tap(tester, find.text('Azul'));
      await _tap(tester, find.text('Gustos y pasatiempos'));
      await _tap(tester, find.text('Tallas'));
      await enter(ProfileField.clothing, 'M');
      await enter(ProfileField.pants, '12');
      await enter(ProfileField.shoeSize, '22');
      await _tap(tester, find.text('Tallas'));
      await _tap(tester, find.text('Lista de regalos'));
      await enter(ProfileField.wishlist, 'Libro');
      await enter(ProfileField.ideas, 'Acuarelas');
      expect(find.text('Guardar cambios'), findsOneWidget);
      await _tap(tester, find.text('Guardar cambios'));
      expect(dependents.edits, 0);
      expect(find.text('Elige un sistema de medida.'), findsOneWidget);
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      await _tap(tester, find.text('MX').last);

      dependents.failEdit = true;
      await _tap(tester, find.text('Guardar cambios'));
      expect(find.text('No se pudo guardar el perfil.'), findsOneWidget);
      expect(dependents.profiles[id]!.displayName, 'Luz');
      expect(dependents.details[id]!.values, {
        ProfileField.likes: 'Dato privado',
      });
      dependents.failEdit = false;
      await _tap(tester, find.text('Guardar cambios'));
      expect(dependents.edits, 1);
      expect(dependents.profiles.keys, [id]);
      expect(dependents.profiles[id]!.displayName, 'Luz María');
      expect(dependents.profiles[id]!.age, 10);
      expect(dependents.links[id], {'grupo-a'});
      final saved = dependents.details[id]!;
      expect(saved.values, {
        ProfileField.avatar: 'star',
        ProfileField.about: 'Le gusta crear.',
        ProfileField.likes: 'Interés privado actualizado',
        ProfileField.hobbies: 'Pintar',
        ProfileField.colors: '#24579A',
        ProfileField.clothing: 'M',
        ProfileField.pants: '12',
        ProfileField.shoeSize: '22',
        ProfileField.shoeSystem: 'MX',
        ProfileField.wishlist: 'Libro',
        ProfileField.ideas: 'Acuarelas',
      });
      expect(saved.visibilitySet, {ProfileField.age, ProfileField.likes});
      expect(
        saved.shared,
        saved.values.keys.toSet().difference({
          ProfileField.likes,
          ProfileField.shoeSystem,
        }),
      );
      await _tap(tester, find.byTooltip('Editar perfil de Luz María'));
      await _show(tester, find.text('Compartir edad'));
      expect(sharing('edad').value, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'solicita permiso y el formulario se habilita al aprobar en la misma sesión',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 680);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final workspace = _PlatformWorkspace();
      await _start(tester, workspace);
      await _tap(tester, find.text('Crear grupo'));
      await _show(tester, find.text('Sin solicitud'));
      expect(find.text('Nombre del grupo'), findsNothing);
      final reason = find.widgetWithText(
        TextFormField,
        'Motivo de la solicitud',
      );
      await _show(tester, reason);
      await tester.enterText(reason, 'Una reunión familiar.');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Solicitar autorización'));
      expect(workspace.platform.actions, ['request']);
      await _tap(tester, find.text('Cancelar solicitud'));
      expect(find.text('Cancelada'), findsOneWidget);
      workspace.platform.permissions.add(
        const CreationAccess(mode: 'once', status: 'approved'),
      );
      await tester.pumpAndSettle();
      await _show(tester, find.text('Nombre del grupo'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Superadministración desaparece al perder el rol vigente', (
    tester,
  ) async {
    final workspace = _PlatformWorkspace();
    await _start(tester, workspace);
    await _tap(tester, find.text('Perfil'));
    expect(find.text('Superadministración'), findsNothing);
    workspace.platform.administrator = true;
    workspace.platform.roles.add(true);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Superadministración'));
    expect(find.textContaining('Usuarios registrados'), findsOneWidget);
    workspace.platform.administrator = false;
    workspace.platform.roles.add(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('Usuarios registrados'), findsNothing);
    expect(
      find.text('Tu cuenta no tiene acceso a Superadministración.'),
      findsOneWidget,
    );
    await _tap(tester, find.byType(BackButton));
    expect(find.text('Superadministración'), findsNothing);
  });
}
