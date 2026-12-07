import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../groups/repositories/workspace_repository.dart';
import 'notification_repository.dart';

String deviceKey() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class PushBinding {
  const PushBinding(this.uid, this.key, this.settings);

  factory PushBinding.fromMap(Map data) => PushBinding(
    data['uid'] as String,
    data['key'] as String,
    PushSettings.fromMap(data),
  );

  final String uid, key;
  final PushSettings settings;

  Map<String, Object> toMap() => {'uid': uid, 'key': key, ...settings.toMap()};
}

final pushIdPattern = RegExp(r'^[A-Za-z0-9_-]{20,64}$');
final _bindingPattern = RegExp(r'^[a-f0-9]{32}$');

class OpenPush {
  const OpenPush(this.id, this.binding);

  static OpenPush? parse(String? raw) {
    final pair = raw?.split(':');
    if (pair == null ||
        pair.length != 2 ||
        !pushIdPattern.hasMatch(pair[0]) ||
        !_bindingPattern.hasMatch(pair[1])) {
      return null;
    }
    return OpenPush(pair[0], pair[1]);
  }

  final String id, binding;
}

abstract interface class PushDevice {
  Future<String> installation();
  Future<PushBinding?> readBinding();
  Future<void> writeBinding(PushBinding? value);
  Future<bool> permitted();
  Future<bool> requestPermission();
  Future<void> openSettings();
  Future<String?> token();
  Future<void> cancelShown();
}

abstract interface class PushWorkspace {
  AndroidPushController? get androidPush;
}

class AndroidPushController extends ChangeNotifier {
  AndroidPushController(this._server, this._device);

  final NotificationRepository _server;
  final PushDevice _device;
  Future<void> _tail = Future.value();
  String? _uid, _lastRegisteredToken;
  DateTime? _registrationTime;
  PushBinding? _binding;
  OpenPush? _pending;
  String? _lastOpen;
  var _generation = 0;
  var _initialized = false;
  var _disposed = false;

  PushSettings settings = const PushSettings();
  bool permitted = false;
  bool busy = false;
  String? error;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _run(
    Future<void> Function() operation, {
    bool interactive = false,
  }) {
    final generation = _generation;
    _tail = _tail.then((_) async {
      if (generation != _generation || _disposed) return;
      busy = interactive;
      if (interactive) error = null;
      _notify();
      try {
        await operation();
      } catch (problem) {
        if (generation == _generation) {
          error = problem is WorkspaceFailure
              ? problem.message
              : 'No se pudieron configurar las notificaciones.';
        }
      } finally {
        busy = false;
        _notify();
      }
    });
    return _tail;
  }

  Future<void> session(String? uid) {
    if (_initialized && _uid == uid) return _tail;
    final first = !_initialized;
    _initialized = true;
    _uid = uid;
    _generation++;
    _lastOpen = null;
    _lastRegisteredToken = null;
    settings = const PushSettings();
    return _run(() async {
      final stored = await _device.readBinding();
      if (!first || stored?.uid != uid || uid == null) {
        if (!first || uid == null) _pending = null;
        await _disarm();
      } else {
        _binding = stored;
      }
      if (uid != null) await _refresh();
    });
  }

  Future<void> _refresh() async {
    if (_uid == null) return;
    settings = await _server.settings();
    permitted = await _device.permitted();
    if (!settings.enabled || !permitted) {
      final current = _binding ?? await _device.readBinding();
      await _disarm();
      if (current?.uid == _uid && current != null) await _detach(current);
    } else {
      await _register();
    }
    error = null;
  }

  Future<void> refresh() => _run(_refresh);

  Future<void> change(PushSettings next) => _run(() async {
    if (_uid == null) return;
    if (next.enabled && !settings.enabled && !await _device.permitted()) {
      permitted = await _device.requestPermission();
      if (!permitted) return;
    }
    if (!next.enabled) {
      final current = _binding;
      await _disarm();
      if (current != null) await _detach(current);
    }
    await _server.update(next);
    settings = next;
    permitted = await _device.permitted();
    if (next.enabled && permitted) await _register();
  }, interactive: true);

  Future<void> tokenChanged(String token) => _run(() async {
    if (_uid != null && settings.enabled && await _device.permitted()) {
      await _register(token);
    }
  });

  Future<void> _register([String? replacement]) async {
    final uid = _uid;
    if (uid == null) return;
    final current = _binding;
    final token = replacement ?? await _device.token();
    if (token == null || uid != _uid) return;
    final lease = current?.uid == uid ? current!.key : deviceKey();
    final time = DateTime.now();
    final fresh =
        _lastRegisteredToken == token &&
        _registrationTime != null &&
        time.difference(_registrationTime!) < const Duration(hours: 12);
    final installation = await _device.installation();
    if (!fresh) {
      for (var attempt = 0; ; attempt++) {
        try {
          if (_uid != uid) return;
          await _server.attach(installation, lease, token);
          break;
        } on WorkspaceFailure catch (failure) {
          if (attempt >= 2 ||
              !const {
                'unavailable',
                'deadline-exceeded',
              }.contains(failure.code)) {
            rethrow;
          }
          await Future<void>.delayed(
            Duration(milliseconds: 250 * (attempt + 1)),
          );
        }
      }
      _lastRegisteredToken = token;
      _registrationTime = time;
    }
    if (_uid != uid) return;
    _binding = PushBinding(uid, lease, settings);
    await _device.writeBinding(_binding);
  }

  Future<void> _disarm() async {
    _binding = null;
    _lastRegisteredToken = null;
    await _device.writeBinding(null);
    await _device.cancelShown();
  }

  Future<void> _detach(PushBinding current) async {
    try {
      await _server
          .detach(await _device.installation(), current.key)
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Android has already cleared the local binding. A later login replaces it on the server.
    }
  }

  Future<void> beforeSignOut() {
    final uid = _uid;
    _uid = null;
    _pending = null;
    _generation++;
    return _run(() async {
      final current = _binding ?? await _device.readBinding();
      await _disarm();
      if (current != null && current.uid == uid) await _detach(current);
    });
  }

  Future<void> openSettings() => _run(_device.openSettings, interactive: true);

  void receiveOpen(String? payload) {
    final parsed = OpenPush.parse(payload);
    if (parsed == null) return;
    _pending = parsed;
    _notify();
  }

  String? takeOpen(String uid) {
    final pending = _pending;
    final current = _binding;
    if (pending == null ||
        current == null ||
        uid != _uid ||
        uid != current.uid) {
      return null;
    }
    _pending = null;
    if (pending.binding != current.key || pending.id == _lastOpen) return null;
    _lastOpen = pending.id;
    return pending.id;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
