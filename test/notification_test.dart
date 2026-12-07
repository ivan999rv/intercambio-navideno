import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/features/inclusion/inclusion_repository.dart';
import 'package:intercambio_navideno/features/notifications/android_push.dart';
import 'package:intercambio_navideno/features/notifications/android_push_controller.dart';
import 'package:intercambio_navideno/features/notifications/notification_repository.dart';
import 'package:intercambio_navideno/features/notifications/push_settings_section.dart';
import 'package:material_ui/material_ui.dart';

class _Server implements NotificationRepository {
  PushSettings options = const PushSettings();
  final attached = <(String, String, String)>[];
  final detached = <(String, String)>[];

  @override
  Future<PushSettings> settings() async => options;
  @override
  Future<void> update(PushSettings settings) async => options = settings;
  @override
  Future<void> attach(
    String installation,
    String binding,
    String token,
  ) async => attached.add((installation, binding, token));
  @override
  Future<void> detach(String installation, String binding) async =>
      detached.add((installation, binding));
  @override
  Future<NotificationDestination> open(String id) async =>
      const NotificationDestination(type: 'paperUpdated');
  @override
  Future<void> invite(String groupId, String email) async {}
  @override
  Future<String> acceptInvitation(String id) async => 'group';
}

class _Device implements PushDevice {
  PushBinding? active;
  bool allowed = false;
  bool grants = false;
  int prompted = 0, cleared = 0, opened = 0;
  @override
  Future<String> installation() async => 'same-installation';
  @override
  Future<PushBinding?> readBinding() async => active;
  @override
  Future<void> writeBinding(PushBinding? value) async => active = value;
  @override
  Future<bool> permitted() async => allowed;
  @override
  Future<bool> requestPermission() async {
    prompted++;
    return allowed = grants;
  }

  @override
  Future<String> token() async => 'initial-token';
  @override
  Future<void> cancelShown() async => cleared++;
  @override
  Future<void> openSettings() async => opened++;
}

void main() {
  const eventId = 'welcome-event-12345678';
  test('un permiso rechazado no vincula el dispositivo; las categorías se conservan', () async {
    final server = _Server();
    final device = _Device();
    final controller = AndroidPushController(server, device);
    addTearDown(controller.dispose);
    await controller.session('first');
    await controller.change(const PushSettings(enabled: true));
    expect(device.prompted, 1);
    expect(server.attached, isEmpty);
    expect(server.options.enabled, isFalse);
    await controller.openSettings();
    expect(device.opened, 1);
    device.grants = true;
    await controller.change(const PushSettings(enabled: true));
    expect(server.options.toMap(), {
      'enabled': true,
      'activity': true,
      'reminders': true,
      'paper': true,
    });
    expect(server.attached, hasLength(1));
    await controller.change(controller.settings.change(reminders: false));
    expect(device.active?.settings.reminders, isFalse);
    expect(device.active?.settings.paper, isTrue);
    final binding = device.active?.key;
    await controller.tokenChanged('rotated-token');
    expect(server.attached.last, (
      'same-installation',
      binding,
      'rotated-token',
    ));
    await controller.change(controller.settings.change(enabled: false));
    expect(server.options.paper, isTrue);
    expect(device.active, isNull);
    expect(server.detached.single, ('same-installation', binding));
  });

  test(
    'cierre de sesión y cambio de cuenta descartan la apertura anterior',
    () async {
      final server = _Server()..options = const PushSettings(enabled: true);
      final device = _Device()..allowed = true;
      final controller = AndroidPushController(server, device);
      addTearDown(controller.dispose);
      await controller.session('first');
      final prior = device.active!.key;
      controller.receiveOpen('$eventId:$prior');
      await controller.beforeSignOut();
      expect(device.active, isNull);
      expect(server.detached, [('same-installation', prior)]);
      await controller.session('second');
      final current = device.active!.key;
      expect(current, isNot(prior));
      controller.receiveOpen('$eventId:$prior');
      expect(controller.takeOpen('second'), isNull);
      controller.receiveOpen('$eventId:$current');
      expect(controller.takeOpen('first'), isNull);
      expect(controller.takeOpen('second'), eventId);
      controller.receiveOpen('$eventId:$current');
      expect(controller.takeOpen('second'), isNull);
    },
  );

  test(
    'la apertura en frío espera a restaurar la cuenta y una vinculación válida',
    () async {
      final server = _Server()..options = const PushSettings(enabled: true);
      final binding = deviceKey();
      final device = _Device()
        ..allowed = true
        ..active = PushBinding('first', binding, server.options);
      final controller = AndroidPushController(server, device);
      addTearDown(controller.dispose);
      controller.receiveOpen('$eventId:$binding');
      expect(controller.takeOpen('first'), isNull);
      await controller.session('first');
      expect(controller.takeOpen('first'), eventId);
      controller.receiveOpen('../../paper:$binding');
      expect(controller.takeOpen('first'), isNull);
    },
  );

  test('reglas de presentación de la campana y exclusión de push en web', () {
    expect(NotificationType.reminderTomorrow.category, PushCategory.reminders);
    expect(NotificationType.paperUpdated.category, PushCategory.paper);
    expect(NotificationType.creationApproved.platformNotice, isTrue);
    expect(NotificationType.exchangeCreated.platformNotice, isFalse);
    expect(
      NotificationType.paperUpdated.body,
      contains('La persona que te Tocó'),
    );
    if (kIsWeb) expect(supportsAndroidPush, isFalse);
  });

  testWidgets(
    'los controles siguen disponibles con permiso denegado y texto al 200 %',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AndroidPushController(_Server(), _Device());
      addTearDown(controller.dispose);
      await controller.session('verified');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SingleChildScrollView(
                child: PushSettingsSection(controller: controller),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Notificaciones push'), findsOneWidget);
      expect(find.text('Novedades del papelito'), findsOneWidget);
      expect(
        find.text('Android no permite las notificaciones.'),
        findsOneWidget,
      );
      expect(find.text('Abrir ajustes de Android'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
