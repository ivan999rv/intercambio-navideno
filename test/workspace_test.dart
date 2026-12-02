import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/toco_app.dart';
import 'package:intercambio_navideno/features/auth/controllers/auth_controller.dart';
import 'package:intercambio_navideno/features/auth/models/auth_user.dart';
import 'package:intercambio_navideno/features/exchanges/models/exchange_budget.dart';
import 'package:intercambio_navideno/features/exchanges/models/gift_exchange.dart';
import 'package:intercambio_navideno/features/groups/models/family_group.dart';
import 'package:intercambio_navideno/features/groups/repositories/workspace_repository.dart';
import 'package:intercambio_navideno/features/invitations/models/group_invitation.dart';
import 'package:intercambio_navideno/features/invitations/screens/join_group_page.dart';
import 'package:intercambio_navideno/features/invitations/services/invitation_platform.dart';
import 'package:intercambio_navideno/features/invitations/services/pending_invitation.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_auth_repository.dart';

class _Workspace implements WorkspaceRepository {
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
        GroupMember(uid, 'Ana Torres', GroupRole.owner),
      ], GroupRole.owner);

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
    final index = exchanges.indexWhere((item) => item.id == exchange.id);
    exchanges[index] = GiftExchange(
      id: exchange.id,
      name: exchange.name,
      description: exchange.description,
      date: exchange.date,
      status: exchange.status.next!,
      budgetCents: exchange.budgetCents,
    );
  }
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
    expect(ExchangeBudget.label(null), 'Sin monto establecido');
    expect(ExchangeBudget.parse('125.50'), 12550);
    expect(ExchangeBudget.parse('125,5'), 12550);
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
    expect(find.text('Aún no tienes intercambios próximos.'), findsOneWidget);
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
      expect(find.text('Sin monto establecido'), findsOneWidget);
      expect(find.text('Borrador'), findsOneWidget);
      await _tap(tester, find.text('Abrir inscripciones'));
      expect(find.text('Inscripciones abiertas'), findsOneWidget);
      await _tap(tester, find.text('Cerrar inscripciones'));
      expect(find.text('Inscripciones cerradas'), findsOneWidget);
      expect(repository.exchanges.single.status, ExchangeStatus.closed);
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
}
