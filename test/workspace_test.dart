import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/toco_app.dart';
import 'package:intercambio_navideno/features/auth/controllers/auth_controller.dart';
import 'package:intercambio_navideno/features/auth/models/auth_user.dart';
import 'package:intercambio_navideno/features/dependents/models/dependent_profile.dart';
import 'package:intercambio_navideno/features/dependents/repositories/dependents_repository.dart';
import 'package:intercambio_navideno/features/exchanges/models/draw_restriction.dart';
import 'package:intercambio_navideno/features/exchanges/models/draw_result.dart';
import 'package:intercambio_navideno/features/exchanges/repositories/draw_results_repository.dart';
import 'package:intercambio_navideno/features/exchanges/screens/administrative_draw_page.dart';
import 'package:intercambio_navideno/features/exchanges/screens/draw_progress_page.dart';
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
import 'package:intercambio_navideno/features/inclusion/inclusion_repository.dart';
import 'package:intercambio_navideno/features/invitations/models/group_invitation.dart';
import 'package:intercambio_navideno/features/invitations/screens/join_group_page.dart';
import 'package:intercambio_navideno/features/invitations/services/invitation_platform.dart';
import 'package:intercambio_navideno/features/invitations/services/pending_invitation.dart';
import 'package:intercambio_navideno/shared/widgets/toco_layout.dart';
import 'package:intercambio_navideno/shared/widgets/workspace_widgets.dart';
import 'package:intercambio_navideno/features/profiles/personal_profiles_repository.dart';
import 'package:intercambio_navideno/features/profiles/personal_details.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_auth_repository.dart';

class _Workspace implements WorkspaceRepository {
  _Workspace({
    this.dependents,
    this.role = GroupRole.owner,
    this.drawResults,
    this.personalProfiles,
    this.inclusion,
  });

  @override
  final DependentsRepository? dependents;
  final GroupRole role;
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
  Future<void> changeRole(String groupId, String uid, GroupRole role) async {}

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

  @override
  Future<void> advanceExchange(String groupId, GiftExchange exchange) async {
    _setStatus(exchange, exchange.status.next!);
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
  Future<GiftExchange> getExchange(String groupId, String exchangeId) async =>
      exchanges.firstWhere((exchange) => exchange.id == exchangeId);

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

class _DrawResults implements DrawResultsRepository {
  int publications = 0;
  bool deviceAllowed = true;
  bool _authenticated = false;
  VoidCallback? onPublish;
  final reveals = <String?>[];
  final personalRequests = <String>[];
  List<DrawGiver> visibleGifts = [(id: 'account_cuenta-1', name: 'Ana Torres')];
  Completer<void>? personalReadGate;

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
      notes: const GiftPreferences(likes: 'Libros de historia'),
      profile: includeProfile
          ? const PersonalDetails(
              values: {
                ProfileField.avatar: 'gift',
                ProfileField.hobbies: 'Cocinar',
              },
            )
          : null,
    );
  }

  @override
  Future<List<DrawGiver>> givers(String groupId, String exchangeId) async =>
      const [
        (id: 'account_cuenta-1', name: 'Ana Torres'),
        (id: 'linked_persona-2', name: 'Elena García'),
      ];

  @override
  Future<List<RevealedAssignment>> reveal(
    String groupId,
    String exchangeId, {
    required String giverId,
  }) async {
    if (!_authenticated) throw const WorkspaceFailure('Sesión antigua');
    _authenticated = false;
    reveals.add(giverId);
    return giverId == 'account_cuenta-1'
        ? [(giverName: 'Ana Torres', recipientName: 'Elena García')]
        : [(giverName: 'Elena García', recipientName: 'Ana Torres')];
  }

  @override
  Set<DrawReauthMethod> get reauthMethods => {DrawReauthMethod.password};

  @override
  Future<bool> confirmOnDevice() async => deviceAllowed;

  @override
  Future<void> reauthenticate(
    DrawReauthMethod method, {
    String? password,
  }) async {
    if (password != 'clave ficticia') {
      throw const WorkspaceFailure('Contraseña incorrecta.');
    }
    _authenticated = true;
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
  final links = <String, Set<String>>{};
  final additionalLinks = <LinkedParticipant>[];
  int readsToFail = 0;
  int creates = 0;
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
  Future<void> createDependent(String uid, String name, int? age) async {
    creates++;
    await createGate?.future;
    final id = 'persona-$creates';
    profiles[id] = DependentProfile(
      id: id,
      displayName: name,
      age: age,
      active: true,
    );
  }

  @override
  Future<bool> editDependent(
    String uid,
    String id,
    String name,
    int? age,
  ) async {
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

  @override
  Future<String?> read() async => entry;

  @override
  Future<void> write(String? value) async => entry = value;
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
}) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final session = auth ?? FakeAuthRepository(initialUser: verifiedUser);
  await tester.pumpWidget(
    TocoApp(
      initialize: () async {},
      createSession: () => AuthController(session),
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
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Abrir mi regalo');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(repository.personalRequests, isEmpty);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Abrir papelito');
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
      expect(find.text('Abrir mi regalo'), findsOneWidget);
      expect(tester.takeException(), isNull);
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
        find.byTooltip('Cambiar rol de Camila Alejandra Ruiz Hernández'),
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
      await _tap(tester, find.text('Compartir edad'));
      await _tap(tester, find.text('Guardar cambios'));
      final own = await profiles.load(verifiedUser.uid);
      expect(own.avatar, ProfileAvatar.gift);
      expect(own.values[ProfileField.age], 42);
      expect(own.shared, {ProfileField.age});

      await _tap(tester, find.text('Inicio'));
      await _tap(tester, find.byTooltip('Menú principal'));
      await _tap(tester, find.text('Personas a mi cargo'));
      await _tap(tester, find.text('Luz'));
      await _tap(tester, find.text('Lista de regalos'));
      final wishes = find.byKey(const ValueKey(ProfileField.wishlist));
      await tester.ensureVisible(wishes);
      await tester.enterText(wishes, 'Rompecabezas');
      await _tap(tester, find.text('Guardar cambios'));
      final managed = await profiles.load(
        verifiedUser.uid,
        dependentId: 'tutora',
      );
      expect(managed.text(ProfileField.wishlist), 'Rompecabezas');
      expect(managed.shared, isEmpty);
      expect(own.text(ProfileField.wishlist), isEmpty);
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
      await _start(
        tester,
        repository,
        auth: auth,
        link: _invitationLink(code),
        store: store,
      );
      expect(jsonDecode(store.entry!), {'code': code, 'uid': null});
      expect(find.text('Iniciar sesión'), findsOneWidget);
      await _tap(tester, find.text('¿No tienes cuenta? Regístrate'));
      for (final (index, input) in [
        (0, 'Ana Torres'),
        (1, 'ana@example.test'),
        (2, 'clave-ficticia'),
        (3, 'clave-ficticia'),
      ]) {
        final field = find.byType(TextFormField).at(index);
        await tester.ensureVisible(field);
        await tester.enterText(field, input);
      }
      await _tap(tester, find.text('Crear cuenta'));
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
      await _tap(tester, find.text('Guardar borrador'));
      expect(find.text('Sin presupuesto establecido'), findsOneWidget);
      expect(find.text('Borrador'), findsOneWidget);
      await _tap(tester, find.text('Abrir inscripciones'));
      expect(find.text('Inscripciones abiertas'), findsOneWidget);
      await _tap(tester, find.text('Cerrar inscripciones'));
      expect(find.text('Inscripciones cerradas'), findsOneWidget);
      expect(repository.exchanges.single.status, ExchangeStatus.closed);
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
      final linkedCard = find.byKey(ValueKey(linked.id));
      await _tap(
        tester,
        find.descendant(
          of: linkedCard,
          matching: find.text('Gustos y preferencias'),
        ),
      );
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
      await _show(tester, find.text('No pueden regalarse entre sí'));

      await _tap(tester, find.text('Realizar sorteo'));
      expect(find.text('Participantes elegibles: 2'), findsOneWidget);
      expect(find.text('Restricciones aplicables: 2'), findsOneWidget);
      expect(find.text(ExchangeBudget.label(25000)).last, findsOneWidget);
      await _tap(tester, find.text('Confirmar simulación'));
      expect(find.textContaining('No hay una asignación'), findsOneWidget);
      await _tap(tester, find.byTooltip('Eliminar restricción').first);
      await _tap(tester, find.byTooltip('Eliminar restricción'));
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
    expect(find.text('Revelación administrativa'), findsNothing);
    expect(find.text('Abrir mi regalo'), findsOneWidget);
    await _tap(tester, find.text('Abrir mi regalo'));
    expect(find.text('Destino privado'), findsNothing);
    expect(service.personalRequests, isEmpty);
    await _tap(tester, find.text('Abrir papelito'));
    expect(service.personalRequests, ['account_cuenta-1']);
    expect(find.text('Destino privado'), findsOneWidget);
    expect(find.text('Libros de historia'), findsNothing);
    expect(find.text(ExchangeBudget.label(45000)), findsOneWidget);
    await _tap(tester, find.text('Ver sus gustos'));
    expect(find.text('Libros de historia'), findsOneWidget);
    expect(find.text('Cocinar'), findsOneWidget);
    await _tap(tester, find.text('Ocultar resultado'));
    expect(find.text('Destino privado'), findsNothing);
    await _tap(tester, find.text('Abrir mi regalo'));
    await _tap(tester, find.text('Abrir papelito'));
    expect(service.publications, 1);
    expect(find.text('Destino privado'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Destino privado'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets(
    'la revelación administrativa exige confirmación en cada apertura',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final service = _DrawResults()..deviceAllowed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: AdministrativeDrawPage(
            repository: service,
            groupId: 'grupo',
            exchangeId: 'regalos',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final eye = find.byTooltip('Revelar resultado de Ana Torres');
      await _tap(tester, eye);
      await _tap(tester, find.text('Continuar'));
      expect(find.text('Contraseña'), findsNothing);
      expect(service.reveals, isEmpty);

      service.deviceAllowed = true;
      await _tap(tester, eye);
      await _tap(tester, find.text('Continuar'));
      await tester.enterText(find.byType(TextField), 'incorrecta');
      await _tap(tester, find.text('Confirmar contraseña'));
      expect(find.text('Contraseña incorrecta.'), findsOneWidget);
      expect(service.reveals, isEmpty);
      await tester.enterText(find.byType(TextField), 'clave ficticia');
      await _tap(tester, find.text('Confirmar contraseña'));
      expect(service.reveals, ['account_cuenta-1']);
      expect(find.text('Ana Torres regala a Elena García'), findsOneWidget);
      await _tap(tester, find.text('Ocultar resultados'));
      expect(find.text('Ana Torres regala a Elena García'), findsNothing);

      expect(find.text('Revelar todas las asignaciones'), findsNothing);
      await _tap(tester, find.byTooltip('Revelar resultado de Elena García'));
      await _tap(tester, find.text('Continuar'));
      expect(service.reveals, ['account_cuenta-1']);
      await tester.enterText(find.byType(TextField), 'clave ficticia');
      await _tap(tester, find.text('Confirmar contraseña'));
      expect(service.reveals, ['account_cuenta-1', 'linked_persona-2']);
      expect(find.text('Ana Torres regala a Elena García'), findsNothing);
      expect(find.text('Elena García regala a Ana Torres'), findsOneWidget);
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
          name: 'Intercambio borrador',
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
    expect(find.text('Intercambio borrador'), findsNothing);
    expect(find.text('Faltan 6 días'), findsOneWidget);
    expect(find.text('Inscripciones abiertas'), findsOneWidget);
    expect(find.text(ExchangeBudget.label(48000)), findsOneWidget);
    final locales = MaterialLocalizations.of(tester.element(exchange));
    final todayLabel = locales.formatFullDate(today);
    expect(
      find.text(todayLabel[0].toUpperCase() + todayLabel.substring(1)),
      findsOneWidget,
    );
    expect(find.text(locales.formatFullDate(date)), findsOneWidget);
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
    expect(find.textContaining('La edad es privada.'), findsOneWidget);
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
    await tester.enterText(find.byType(TextFormField).last, '68');
    await _tap(tester, find.text('Guardar perfil'));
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
      expect(find.text('Editar perfil'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
