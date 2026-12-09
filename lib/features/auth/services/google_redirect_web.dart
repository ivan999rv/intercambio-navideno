import 'package:web/web.dart' as web;

const _key = 'toco.googleRedirect.v1';

bool markGoogleRedirect() {
  try {
    web.window.sessionStorage.setItem(_key, '1');
    return true;
  } catch (_) {
    return false;
  }
}

bool hasGoogleRedirect() {
  try {
    return web.window.sessionStorage.getItem(_key) == '1';
  } catch (_) {
    return false;
  }
}

void clearGoogleRedirect() {
  try {
    web.window.sessionStorage.removeItem(_key);
  } catch (_) {
    // Browser storage can be unavailable in an embedded view.
  }
}
