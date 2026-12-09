import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/group_invitation.dart';
import 'invitation_platform.dart';

typedef PendingInvitation = ({String? code, String? uid});

abstract interface class PendingInvitationStore {
  Future<String?> read();
  Future<void> write(String? entry);
}

class PlatformPendingInvitationStore implements PendingInvitationStore {
  const PlatformPendingInvitationStore();

  @override
  Future<String?> read() => readPendingInvitation();

  @override
  Future<void> write(String? entry) => writePendingInvitation(entry);
}

class PendingInvitationController extends ValueNotifier<PendingInvitation?> {
  PendingInvitationController(this._store) : super(null) {
    restored = _restore();
  }

  final PendingInvitationStore? _store;
  late final Future<void> restored;
  Future<bool> _lastWrite = Future.value(true);
  PendingInvitation? _saved;
  bool get canRedirect => value == null || (_saved != null && _saved == value);
  bool _disposed = false;

  Future<void> _restore() async {
    try {
      final entry = await _store?.read();
      if (_disposed || entry == null) return;
      final data = jsonDecode(entry);
      if (data case {'code': final String code, 'uid': final String? uid}) {
        if (InvitationCode.normalize(code) == code) {
          value = _saved = (code: code, uid: uid);
        }
      }
    } catch (_) {
      // The incoming link can still be reviewed if local storage is unavailable.
    }
  }

  Future<void> capture(Uri uri) async {
    if (!InvitationCode.isInvitationLink(uri)) return;
    final code = InvitationCode.fromLink(uri);
    await restored;
    if (_disposed) return;

    if (code == null) {
      value ??= (code: null, uid: null);
      clearInvitationLink(uri);
      return;
    }
    if (value?.code != code) _save((code: code, uid: null));
    if (await _lastWrite) clearInvitationLink(uri);
  }

  void bind(String uid) {
    final pending = value;
    if (pending case (code: final String code, uid: null)) {
      _save((code: code, uid: uid));
    }
  }

  Future<void> captureCode(String raw) async {
    final code = InvitationCode.normalize(raw);
    await restored;
    if (_disposed || code == null) return;
    if (value?.code != code) _save((code: code, uid: null));
    await _lastWrite;
  }

  Future<void> dismiss(PendingInvitation pending) async {
    if (_disposed || value != pending) return;
    _save(null);
    await _lastWrite;
  }

  void _save(PendingInvitation? pending) {
    final entry = pending?.code == null
        ? null
        : jsonEncode({'code': pending!.code, 'uid': pending.uid});
    _lastWrite = _lastWrite.then((_) async {
      final store = _store;
      if (store == null) return false;
      try {
        await store.write(entry);
        _saved = pending;
        return true;
      } catch (_) {
        return false;
      }
    });
    value = pending;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
