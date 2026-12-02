import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

@JS('tocoInitialInvitationUrl')
external String? get _initialUrl;

@JS('tocoInitialInvitationUrl')
external set _initialUrl(String? value);

const _storageKey = 'toco.pendingInvitation.v1';

Uri? takeInitialWebInvitation() {
  final initial = _initialUrl;
  _initialUrl = null;
  return initial == null ? Uri.base : Uri.tryParse(initial);
}

Future<Uri?> takeInitialNativeInvitation() async => null;

void Function() watchInvitationLinks(void Function(Uri) onLink) {
  final callback = ((web.Event _) => onLink(Uri.base)).toJS;
  web.window.addEventListener('hashchange', callback);
  return () => web.window.removeEventListener('hashchange', callback);
}

Future<bool> shareInvitation(Uri link) async {
  final navigator = web.window.navigator;
  if (!navigator.has('share')) return false;
  try {
    await navigator
        .share(web.ShareData(title: 'Tocó', url: link.toString()))
        .toDart;
  } catch (_) {
    // A dismissed share sheet leaves the invitation unchanged.
  }
  return true;
}

Future<String?> readPendingInvitation() async =>
    web.window.localStorage.getItem(_storageKey);

Future<void> writePendingInvitation(String? entry) async {
  final storage = web.window.localStorage;
  if (entry == null) {
    storage.removeItem(_storageKey);
  } else {
    storage.setItem(_storageKey, entry);
  }
}

void clearInvitationLink(Uri captured) {
  final uri = Uri.base;
  if (uri.fragment != captured.fragment) return;
  final history = web.window.history;
  history.replaceState(history.state, '', uri.removeFragment().toString());
}
