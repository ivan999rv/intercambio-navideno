import 'package:material_ui/material_ui.dart';

import '../../features/auth/controllers/auth_controller.dart';
import '../../features/groups/repositories/workspace_repository.dart';
import '../../features/invitations/services/pending_invitation.dart';
import '../../features/startup/startup_page.dart';

class AppHome extends StatelessWidget {
  const AppHome({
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
  Widget build(BuildContext context) => StartupPage(
    initialize: initialize,
    createSession: createSession,
    createWorkspace: createWorkspace,
    initialInvitationUri: initialInvitationUri,
    loadInitialInvitation: loadInitialInvitation,
    invitationStore: invitationStore,
  );
}
