import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/services/workspace_callable.dart';

enum PushCategory { activity, reminders, paper }

class PushSettings {
  const PushSettings({
    this.enabled = false,
    this.activity = true,
    this.reminders = true,
    this.paper = true,
  });

  factory PushSettings.fromMap(Map data) => PushSettings(
    enabled: data['enabled'] == true,
    activity: data['activity'] != false,
    reminders: data['reminders'] != false,
    paper: data['paper'] != false,
  );

  final bool enabled, activity, reminders, paper;

  Map<String, bool> toMap() => {
    'enabled': enabled,
    'activity': activity,
    'reminders': reminders,
    'paper': paper,
  };

  bool permits(PushCategory category) => switch (category) {
    PushCategory.activity => activity,
    PushCategory.reminders => reminders,
    PushCategory.paper => paper,
  };

  PushSettings change({
    bool? enabled,
    bool? activity,
    bool? reminders,
    bool? paper,
  }) => PushSettings(
    enabled: enabled ?? this.enabled,
    activity: activity ?? this.activity,
    reminders: reminders ?? this.reminders,
    paper: paper ?? this.paper,
  );
}

class NotificationDestination {
  const NotificationDestination({
    required this.type,
    this.groupId,
    this.groupName,
    this.exchangeId,
    this.requestId,
    this.giverId,
  });

  factory NotificationDestination.fromMap(Map data) => NotificationDestination(
    type: data['type'] as String,
    groupId: data['groupId'] as String?,
    groupName: data['groupName'] as String?,
    exchangeId: data['exchangeId'] as String?,
    requestId: data['requestId'] as String?,
    giverId: data['giverId'] as String?,
  );

  final String type;
  final String? groupId, groupName, exchangeId, requestId, giverId;
}

abstract interface class NotificationRepository {
  Future<PushSettings> settings();
  Future<void> update(PushSettings settings);
  Future<void> attach(String installation, String binding, String token);
  Future<void> detach(String installation, String binding);
  Future<NotificationDestination> open(String id);
  Future<void> invite(String groupId, String email);
  Future<String> acceptInvitation(String id);
}

class FunctionsNotificationRepository implements NotificationRepository {
  const FunctionsNotificationRepository(this.functions, this.auth);

  final FirebaseFunctions functions;
  final FirebaseAuth auth;

  Future<Map> _call(String action, [Map<String, Object> data = const {}]) =>
      callWorkspace(functions, auth, 'manageNotifications', {
        'action': action,
        ...data,
      }, timeout: const Duration(seconds: 12));

  @override
  Future<PushSettings> settings() async =>
      PushSettings.fromMap(await _call('settings'));

  @override
  Future<void> update(PushSettings settings) async =>
      _call('update', settings.toMap());

  @override
  Future<void> attach(
    String installation,
    String binding,
    String token,
  ) async => _call('attach', {
    'installation': installation,
    'binding': binding,
    'token': token,
  });

  @override
  Future<void> detach(String installation, String binding) async =>
      _call('detach', {'installation': installation, 'binding': binding});

  @override
  Future<NotificationDestination> open(String id) async =>
      NotificationDestination.fromMap(await _call('open', {'id': id}));

  @override
  Future<void> invite(String groupId, String email) async =>
      _call('invite', {'groupId': groupId, 'email': email});

  @override
  Future<String> acceptInvitation(String id) async =>
      (await _call('acceptInvitation', {'id': id}))['groupId'] as String;
}

abstract interface class NotificationWorkspace {
  NotificationRepository get notifications;
}
