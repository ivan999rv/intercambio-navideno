import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/controllers/auth_controller.dart';
import '../features/groups/repositories/workspace_repository.dart';
import '../features/invitations/services/pending_invitation.dart';
import 'app_config.dart';
import 'toco_environment.dart';
import 'navigation/app_home.dart';
import 'theme/toco_theme.dart';

class TocoApp extends StatelessWidget {
  const TocoApp({
    required this.initialize,
    required this.createSession,
    this.createWorkspace,
    this.initialInvitationUri,
    this.loadInitialInvitation,
    this.invitationStore,
    super.key,
  });

  final Future<void> Function() initialize;
  final AuthController Function() createSession;
  final WorkspaceRepository? Function()? createWorkspace;
  final Uri? initialInvitationUri;
  final Future<Uri?> Function()? loadInitialInvitation;
  final PendingInvitationStore? invitationStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.name,
      initialRoute: '/',
      debugShowCheckedModeBanner: false,
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: TocoTheme.light,
      builder: kIsWeb && useFirebaseEmulators
          ? (context, child) => ColoredBox(
              color: TocoPalette.white,
              child: Padding(
                // Leave room for the Firebase Auth SDK warning below the app.
                padding: EdgeInsets.only(
                  bottom: MediaQuery.sizeOf(context).width < 360 ? 56 : 40,
                ),
                child: child,
              ),
            )
          : null,
      home: AppHome(
        initialize: initialize,
        createSession: createSession,
        createWorkspace: createWorkspace,
        initialInvitationUri: initialInvitationUri,
        loadInitialInvitation: loadInitialInvitation,
        invitationStore: invitationStore,
      ),
    );
  }
}
