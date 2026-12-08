import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../app/toco_environment.dart';
import '../../features/auth/controllers/auth_controller.dart';
import '../../features/auth/models/auth_failure.dart';
import '../../features/auth/repositories/firestore_profile_repository.dart';
import '../../features/auth/services/firebase_auth_service.dart';
import '../../features/exchanges/repositories/functions_draw_results_repository.dart';
import '../../features/groups/repositories/workspace_repository.dart';
import '../../features/inclusion/firestore_inclusion_repository.dart';
import '../../features/notifications/android_push.dart';
import '../../features/notifications/notification_repository.dart';
import '../../firebase_options.dart';
import 'firestore_workspace_repository.dart';

Future<void>? _emulatorSetup;
AndroidPush? _androidPush;
FirebaseFunctions get _functions =>
    FirebaseFunctions.instanceFor(region: 'us-central1');

Future<void> initializeFirebase() async {
  final environment = tocoEnvironment;
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (environment == TocoEnvironment.local) {
    await (_emulatorSetup ??= _connectEmulators());
  } else if (const bool.fromEnvironment('TOCO_ENABLE_APP_CHECK')) {
    const siteKey = String.fromEnvironment('TOCO_RECAPTCHA_SITE_KEY');
    if (kIsWeb && siteKey.isEmpty) {
      throw StateError('Falta la clave pública de App Check web.');
    }
    await FirebaseAppCheck.instance.activate(
      providerWeb: kIsWeb ? ReCaptchaEnterpriseProvider(siteKey) : null,
      providerAndroid: const AndroidPlayIntegrityProvider(),
    );
  }
  await FirebaseAuth.instance.setLanguageCode('es');
  if (supportsAndroidPush) {
    await (_androidPush ??= AndroidPush(
      FunctionsNotificationRepository(_functions, FirebaseAuth.instance),
      FirebaseAuth.instance,
    )).start();
  }
}

Future<void> _connectEmulators() async {
  final host = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? '10.0.2.2'
      : 'localhost';

  try {
    await FirebaseAuth.instance.useAuthEmulator(
      host,
      9099,
      automaticHostMapping: false,
    );
    FirebaseFirestore.instance.useFirestoreEmulator(
      host,
      8080,
      automaticHostMapping: false,
    );
    _functions.useFunctionsEmulator(host, 5001, automaticHostMapping: false);
  } catch (_) {
    _emulatorSetup = null;
    rethrow;
  }
}

AuthController createAuthController() => AuthController(
  FirebaseAuthService(
    FirebaseAuth.instance,
    useEmulators: useFirebaseEmulators,
    beforeSignOut: _androidPush?.controller.beforeSignOut,
  ),
  FirestoreProfileRepository(FirebaseFirestore.instance),
  useProductionFirebase
      ? (code, email) async {
          try {
            final call = _functions.httpsCallable(
              'authorizeRegistration',
              options: HttpsCallableOptions(
                timeout: const Duration(seconds: 12),
              ),
            );
            await call.call<Object?>({'code': code, 'email': email});
          } on FirebaseFunctionsException catch (error) {
            throw AuthFailure(
              error.message ?? 'No se pudo validar la invitación.',
            );
          }
        }
      : null,
);

WorkspaceRepository createWorkspaceRepository() => FirestoreWorkspaceRepository(
  FirebaseFirestore.instance,
  _functions,
  FirebaseAuth.instance,
  androidPush: _androidPush?.controller,
  inclusion: FirestoreInclusionRepository(
    FirebaseFirestore.instance,
    _functions,
    FirebaseAuth.instance,
  ),
  drawResults: FunctionsDrawResultsRepository(
    _functions,
    FirebaseAuth.instance,
  ),
);
