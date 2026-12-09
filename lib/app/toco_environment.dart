enum TocoEnvironment { local, production }

const tocoWebHost = 'toco-aaae8.web.app';

String? sameOriginAuthDomain(Uri url, TocoEnvironment environment) =>
    environment == TocoEnvironment.production &&
        url.scheme == 'https' &&
        url.host == tocoWebHost &&
        url.port == 443
    ? tocoWebHost
    : null;

const _mode = String.fromEnvironment('TOCO_ENV');
const _legacyLocal = bool.fromEnvironment('TOCO_USE_EMULATORS');
const useFirebaseEmulators = _mode == 'local' || (_mode == '' && _legacyLocal);
const useProductionFirebase = _mode == 'production' && !_legacyLocal;

TocoEnvironment resolveTocoEnvironment(
  String mode, {
  bool legacyLocal = false,
}) => switch ((mode, legacyLocal)) {
  ('local', _) || ('', true) => TocoEnvironment.local,
  ('production', false) => TocoEnvironment.production,
  _ => throw StateError('Debes seleccionar un entorno de Tocó válido.'),
};

TocoEnvironment get tocoEnvironment =>
    resolveTocoEnvironment(_mode, legacyLocal: _legacyLocal);
