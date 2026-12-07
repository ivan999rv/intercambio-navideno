import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../features/auth/controllers/auth_controller.dart';
import '../../features/auth/repositories/firestore_profile_repository.dart';
import '../../features/auth/services/firebase_auth_service.dart';
import '../../features/exchanges/repositories/functions_draw_results_repository.dart';
import '../../features/groups/repositories/workspace_repository.dart';
import '../../features/inclusion/firestore_inclusion_repository.dart';
import '../../features/notifications/android_push.dart';
import '../../features/notifications/notification_repository.dart';
import '../../firebase_options.dart';
import 'firestore_workspace_repository.dart';

const useFirebaseEmulators = bool.fromEnvironment('TOCO_USE_EMULATORS');
Future<void>? _emulatorSetup;
AndroidPush? _androidPush;

Future<void> initializeFirebase() async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (useFirebaseEmulators) {
    await (_emulatorSetup ??= _connectEmulators());
  }
  await FirebaseAuth.instance.setLanguageCode('es');
  if (supportsAndroidPush) {
    await (_androidPush ??= AndroidPush(
      FunctionsNotificationRepository(
        FirebaseFunctions.instance,
        FirebaseAuth.instance,
      ),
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
    FirebaseFunctions.instance.useFunctionsEmulator(
      host,
      5001,
      automaticHostMapping: false,
    );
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
  useFirebaseEmulators
      ? FirestoreProfileRepository(FirebaseFirestore.instance)
      : null,
);

WorkspaceRepository? createWorkspaceRepository() => useFirebaseEmulators
    ? FirestoreWorkspaceRepository(
        FirebaseFirestore.instance,
        FirebaseFunctions.instance,
        FirebaseAuth.instance,
        androidPush: _androidPush?.controller,
        inclusion: FirestoreInclusionRepository(
          FirebaseFirestore.instance,
          FirebaseFunctions.instance,
          FirebaseAuth.instance,
        ),
        drawResults: FunctionsDrawResultsRepository(
          FirebaseFunctions.instance,
          FirebaseAuth.instance,
        ),
      )
    : null;
