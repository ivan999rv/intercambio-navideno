import 'package:flutter/services.dart';

const _invitations = MethodChannel('com.toco.intercambios/invitations');

Uri? takeInitialWebInvitation() => null;

Future<Uri?> takeInitialNativeInvitation() async {
  try {
    final link = await _invitations.invokeMethod<String>('takeInitialLink');
    return link == null ? null : Uri.tryParse(link);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

void Function() watchInvitationLinks(void Function(Uri) onLink) {
  _invitations.setMethodCallHandler((call) async {
    if (call.method == 'openLink' && call.arguments is String) {
      final uri = Uri.tryParse(call.arguments as String);
      if (uri != null) onLink(uri);
    }
  });
  return () => _invitations.setMethodCallHandler(null);
}

Future<bool> shareInvitation(Uri link) async {
  const channel = MethodChannel('com.toco.intercambios/share');
  try {
    return await channel.invokeMethod<bool>('shareText', link.toString()) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

Future<String?> readPendingInvitation() =>
    _invitations.invokeMethod<String>('readPending');

Future<void> writePendingInvitation(String? entry) =>
    _invitations.invokeMethod<void>('writePending', entry);

void clearInvitationLink(Uri captured) {}
