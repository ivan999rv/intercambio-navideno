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
import 'package:intercambio_navideno/features/exchanges/models/exchange_budget.dart';
import 'package:intercambio_navideno/features/exchanges/models/exchange_participation.dart';
import 'package:intercambio_navideno/features/exchanges/models/gift_exchange.dart';
import 'package:intercambio_navideno/features/exchanges/repositories/exchange_participation_repository.dart';
import 'package:intercambio_navideno/features/groups/models/family_group.dart';
import 'package:intercambio_navideno/features/groups/repositories/workspace_repository.dart';
import 'package:intercambio_navideno/features/invitations/models/group_invitation.dart';
import 'package:intercambio_navideno/features/invitations/screens/join_group_page.dart';
import 'package:intercambio_navideno/features/invitations/services/invitation_platform.dart';
import 'package:intercambio_navideno/features/invitations/services/pending_invitation.dart';
import 'package:intercambio_navideno/shared/widgets/workspace_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_auth_repository.dart';

class _Workspace implements WorkspaceRepository {
  _Workspace({this.dependents, this.role = GroupRole.owner, this.drawResults});

  @override
  final DependentsRepository? dependents;
  final GroupRole role;
  @override
  final DrawResultsRepository? drawResults;

  @override
  final _Participation participation = _Participation();

  final groups = <FamilyGroup>[];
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

  @override
  Future<void> finalize(String groupId, String exchangeId) async {
    publications++;
    onPublish?.call();
  }

  @override
  Future<PersonalDrawResult> personalResult(
    String groupId,
    String exchangeId,
    String giverId,
  ) async {
    personalRequests.add(giverId);
    return PersonalDrawResult(
      recipientName: 'Destino privado',
      deliveryDate: DateTime.utc(2027, 12, 24),
      budgetCents: 45000,
      notes: const GiftPreferences(likes: 'Libros de historia'),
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
    String? giverId,
  }) async {
    if (!_authenticated) throw const WorkspaceFailure('Sesión antigua');
    _authenticated = false;
    reveals.add(giverId);
    return [
      (giverName: 'Ana Torres', recipientName: 'Elena García'),
      if (giverId == null)
        (giverName: 'Elena García', recipientName: 'Ana Torres'),
    ];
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

class _Dependents implements DependentsRepository {
  final profiles = <String, DependentProfile>{};
  final links = <String, Set<String>>{};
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

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      160,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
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
    await _tap(tester, find.text('Crear grupo'));
    await tester.enterText(
      find.byType(TextFormField).first,
      'Familia ficticia',
    );
    await _tap(tester, find.widgetWithText(FilledButton, 'Crear grupo'));
    expect(repository.created, 1);
    expect(find.text('Integrantes (1)'), findsOneWidget);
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
      await _tap(tester, find.text('Iván Ramos'));
      expect(find.text('Participantes seleccionados (2)'), findsOneWidget);
      await _tap(tester, find.text('Guardar selección'));
      expect(repository.participation.entries['regalos'], {self.id, linked.id});
      expect(find.text('Participantes registrados (2)'), findsOneWidget);
      final linkedCard = find.ancestor(
        of: find.text('Elena García'),
        matching: find.byType(WorkspaceCard),
      );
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
      await tester.enterText(find.byType(TextField).last, 'Una novela.');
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
        find.ancestor(
          of: find.text('Familia A'),
          matching: find.byWidgetPredicate(
            (widget) => widget is WorkspaceCard && widget.onTap != null,
          ),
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
    expect(service.personalRequests, isEmpty);
    expect(find.text('Destino privado'), findsNothing);
    expect(find.text('Realizar sorteo'), findsNothing);
    expect(find.text('¿Quién te Tocó?'), findsOneWidget);
    await _tap(tester, find.text('¿Quién te Tocó?'));
    expect(find.text('Destino privado'), findsNothing);
    await _tap(tester, find.text('Abrir regalo'));
    expect(service.personalRequests, ['account_cuenta-1']);
    expect(find.text('Destino privado'), findsOneWidget);
    expect(find.text('Libros de historia'), findsOneWidget);
    expect(find.text(ExchangeBudget.label(45000)), findsOneWidget);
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

      await _tap(tester, find.text('Revelar todas las asignaciones'));
      await _tap(tester, find.text('Continuar'));
      expect(service.reveals, ['account_cuenta-1']);
      await tester.enterText(find.byType(TextField), 'clave ficticia');
      await _tap(tester, find.text('Confirmar contraseña'));
      expect(service.reveals, ['account_cuenta-1', null]);
      expect(find.text('Ana Torres regala a Elena García'), findsOneWidget);
      expect(find.text('Elena García regala a Ana Torres'), findsOneWidget);
    },
  );

  testWidgets('móvil a 200 % muestra navegación y controles sin desbordarse', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(300, 530);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _start(tester, _Workspace());
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, find.text('Crear grupo'));
    expect(find.text('Nombre del grupo'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
    expect(find.text('Que nadie se quede fuera'), findsOneWidget);
    expect(find.text('Personas registradas (0)'), findsOneWidget);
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
    expect(
      find.text(
        'Tú administras este perfil. Solo tú puedes consultar su edad.',
      ),
      findsOneWidget,
    );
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
    expect(find.text('Personas registradas (1)'), findsOneWidget);
    expect(find.text('Perfil activo'), findsOneWidget);
    expect(find.text('Editar perfil'), findsNothing);
    await _tap(tester, find.byTooltip('Acciones de Luz'));
    await _tap(tester, find.text('Editar perfil'));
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
    expect(find.text('Personas vinculadas al grupo'), findsOneWidget);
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
    await _tap(tester, find.byTooltip('Acciones de Luz María'));
    expect(find.text('Editar perfil'), findsNothing);
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('Familia A'));
    expect(
      find.text('Este grupo todavía no tiene personas vinculadas disponibles.'),
      findsOneWidget,
    );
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
      final edit = find.text('Editar perfil');
      expect(edit, findsOneWidget);
      expect(tester.getRect(edit).left, greaterThanOrEqualTo(0));
      expect(tester.getRect(edit).right, lessThanOrEqualTo(320));
      final menuRect = tester.getRect(find.text('Editar perfil'));
      expect(menuRect.left, greaterThanOrEqualTo(0));
      expect(menuRect.right, lessThanOrEqualTo(320));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Editar perfil'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
