import 'package:flutter/widgets.dart';

import 'app/toco_app.dart';
import 'core/services/firebase_startup.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const TocoApp(
      initialize: initializeFirebase,
      createSession: createAuthController,
    ),
  );
}
