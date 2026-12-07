import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:flutter/widgets.dart';

import 'app/toco_app.dart';
import 'core/services/firebase_startup.dart';
import 'features/invitations/services/invitation_platform.dart';
import 'features/invitations/services/pending_invitation.dart';
import 'features/notifications/android_push.dart';

void main() {
  final initialInvitationUri = takeInitialWebInvitation();
  WidgetsFlutterBinding.ensureInitialized();
  registerAndroidBackgroundHandler();
  if (kIsWeb) usePathUrlStrategy();
  runApp(
    TocoApp(
      initialize: initializeFirebase,
      createSession: createAuthController,
      createWorkspace: createWorkspaceRepository,
      initialInvitationUri: initialInvitationUri,
      loadInitialInvitation: takeInitialNativeInvitation,
      invitationStore: const PlatformPendingInvitationStore(),
    ),
  );
}
