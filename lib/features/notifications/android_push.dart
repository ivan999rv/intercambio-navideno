import 'dart:async';
import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/toco_environment.dart';
import '../../firebase_options.dart';
import 'android_push_controller.dart';
import 'notification_repository.dart';

const _emulated = useFirebaseEmulators;
const _live =
    bool.fromEnvironment('TOCO_ENABLE_ANDROID_PUSH') && useProductionFirebase;

bool get supportsAndroidPush =>
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.android &&
    (_emulated || _live);

void registerAndroidBackgroundHandler() {
  if (supportsAndroidPush && _live) {
    FirebaseMessaging.onBackgroundMessage(_receiveInBackground);
  }
}

@pragma('vm:entry-point')
Future<void> _receiveInBackground(RemoteMessage message) async {
  if (!_live) return;
  try {
    DartPluginRegistrant.ensureInitialized();
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    await _AndroidDevice().present(message.data);
  } catch (_) {
    // The internal inbox remains available if Android cannot display a message.
  }
}

class AndroidPush {
  AndroidPush(NotificationRepository repository, this._auth) {
    controller = AndroidPushController(repository, _device);
  }

  final FirebaseAuth _auth;
  final _device = _AndroidDevice();
  late final AndroidPushController controller;
  Future<void>? _startup;

  Future<void> start() => _startup ??= _start();

  Future<void> _start() async {
    try {
      await _device.initialize(controller.receiveOpen);
      _auth.userChanges().listen((user) {
        unawaited(
          controller.session(user?.emailVerified == true ? user!.uid : null),
        );
      });
      AppLifecycleListener(onResume: () => unawaited(controller.refresh()));
      if (_live) {
        // The current server contract registers FCM tokens, not installation IDs.
        // ignore: deprecated_member_use
        FirebaseMessaging.instance.onTokenRefresh.listen(
          (token) => unawaited(controller.tokenChanged(token)),
          onError: (Object _) {},
        );
        FirebaseMessaging.onMessage.listen((message) async {
          try {
            await _device.present(message.data);
          } catch (_) {
            /* Inbox persists. */
          }
        });
      }
    } catch (_) {
      // Startup and authentication remain available if the Android plugin fails.
      _startup = null;
    }
  }
}

class _AndroidDevice implements PushDevice {
  final _storage = SharedPreferencesAsync();
  final _notifications = FlutterLocalNotificationsPlugin();
  static const _binding = 'toco.push.binding';
  static const _recent = 'toco.push.recent';
  static const _installation = 'toco.push.installation';
  static const _settings = MethodChannel(
    'com.toco.intercambios/notification_settings',
  );
  static const _init = InitializationSettings(
    android: AndroidInitializationSettings('ic_toco_notification'),
  );

  AndroidFlutterLocalNotificationsPlugin get _android => _notifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()!;

  static (String, String) _channel(PushCategory category) => switch (category) {
    PushCategory.activity => ('toco_activity', 'Actividad de Tocó'),
    PushCategory.reminders => (
      'toco_reminders',
      'Recordatorios de intercambios',
    ),
    PushCategory.paper => ('toco_paper', 'Novedades del papelito'),
  };

  Future<void> initialize(ValueChanged<String?> onOpen) async {
    await _notifications.initialize(
      settings: _init,
      onDidReceiveNotificationResponse: (response) => onOpen(response.payload),
    );
    for (final category in PushCategory.values) {
      final (id, name) = _channel(category);
      await _android.createNotificationChannel(
        AndroidNotificationChannel(id, name, importance: Importance.high),
      );
    }
    final launch = await _notifications.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      onOpen(launch?.notificationResponse?.payload);
    }
  }

  @override
  Future<String> installation() async {
    final existing = await _storage.getString(_installation);
    if (existing != null) return existing;
    final created = deviceKey();
    await _storage.setString(_installation, created);
    return created;
  }

  @override
  Future<PushBinding?> readBinding() async {
    final raw = await _storage.getString(_binding);
    if (raw == null) return null;
    try {
      return PushBinding.fromMap(jsonDecode(raw) as Map);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> writeBinding(PushBinding? value) => value == null
      ? _storage.remove(_binding)
      : _storage.setString(_binding, jsonEncode(value.toMap()));

  @override
  Future<bool> permitted() async =>
      await _android.areNotificationsEnabled() == true;

  @override
  Future<bool> requestPermission() async =>
      await _android.requestNotificationsPermission() == true;

  @override
  Future<void> openSettings() => _settings.invokeMethod<void>('openSettings');

  @override
  Future<String?> token() async {
    if (_emulated) return 'toco_sim_${await installation()}';
    if (!_live) return null;
    // The current server contract uses the FCM token for authorized direct sends.
    // ignore: deprecated_member_use
    return FirebaseMessaging.instance.getToken();
  }

  @override
  Future<void> cancelShown() async {
    await _notifications.cancelAll();
    await _storage.remove(_recent);
  }

  Future<void> present(Map<String, dynamic> data) async {
    final route = OpenPush.parse('${data['id']}:${data['binding']}');
    final category = PushCategory.values
        .where((value) => value.name == data['category'])
        .firstOrNull;
    final expires = int.tryParse(data['expires']?.toString() ?? '');
    final title = data['title'];
    final body = data['body'];
    if (route == null ||
        category == null ||
        expires == null ||
        expires <= DateTime.now().millisecondsSinceEpoch ||
        title is! String ||
        title.length > 120 ||
        body is! String ||
        body.length > 240) {
      return;
    }
    Future<bool> allowed() async {
      final current = await readBinding();
      return current != null &&
          current.uid == FirebaseAuth.instance.currentUser?.uid &&
          current.key == route.binding &&
          current.settings.enabled &&
          current.settings.permits(category) &&
          await permitted();
    }

    if (!await allowed()) return;
    final recent = await _storage.getStringList(_recent) ?? [];
    final event = '${route.binding}:${route.id}';
    if (recent.contains(event)) return;
    final (channel, label) = _channel(category);
    var id = 0x811c9dc5;
    for (final char in route.id.codeUnits) {
      id = ((id ^ char) * 0x01000193) & 0x7fffffff;
    }
    await _notifications.show(
      id: id,
      title: title,
      body: body,
      payload: '${route.id}:${route.binding}',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel,
          label,
          icon: 'ic_toco_notification',
          tag: route.id,
          onlyAlertOnce: true,
          priority: Priority.high,
          importance: Importance.high,
          visibility: NotificationVisibility.private,
        ),
      ),
    );
    if (!await allowed()) {
      await _notifications.cancel(id: id, tag: route.id);
      return;
    }
    await _storage.setStringList(_recent, [event, ...recent.take(99)]);
  }
}
