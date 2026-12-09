import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/brand_header.dart';
import '../../../shared/widgets/centered_content.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../../home/home_page.dart';
import '../../invitations/screens/join_group_page.dart';
import '../../invitations/services/pending_invitation.dart';
import '../controllers/auth_controller.dart';
import '../widgets/auth_form_frame.dart';
import '../widgets/auth_link.dart';
import '../widgets/invited_google_dialog.dart';
import 'register_page.dart';
import 'reset_password_page.dart';
import 'sign_in_page.dart';
import 'verify_email_page.dart';

class AuthFlow extends StatelessWidget {
  const AuthFlow({
    required this.controller,
    required this.pendingInvitation,
    this.workspace,
    super.key,
  });

  final AuthController controller;
  final WorkspaceRepository? workspace;
  final PendingInvitationController pendingInvitation;

  Widget _beforeVerification(Widget child) {
    final pending = pendingInvitation.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: child),
        if (pending != null)
          AuthLink(
            label: 'Cancelar invitación',
            onPressed: controller.busy
                ? null
                : () => pendingInvitation.dismiss(pending),
          ),
      ],
    );
  }

  Widget _signedIn(BuildContext context) {
    final user = controller.user!;
    final pending = pendingInvitation.value;
    if (pending == null) {
      return HomePage(
        key: ValueKey(user.uid),
        controller: controller,
        repository: workspace,
      );
    }

    bool sameSession() =>
        controller.stage == AuthStage.signedIn &&
        controller.user?.uid == user.uid &&
        pendingInvitation.value == pending;
    void cancel() => pendingInvitation.dismiss(pending);

    final repository = workspace;
    if (pending.code == null || pending.uid != user.uid || repository == null) {
      final differentAccount = pending.uid != null && pending.uid != user.uid;
      return WorkspacePage(
        title: 'Invitación pendiente',
        children: [
          WorkspaceNotice(
            message: pending.code == null
                ? 'El enlace de invitación no es válido.'
                : differentAccount
                ? 'Esta invitación está pendiente en otra cuenta.'
                : 'La revisión de invitaciones no está disponible en este entorno.',
          ),
          if (differentAccount)
            OutlinedButton(
              onPressed: controller.busy ? null : controller.signOut,
              child: const Text('Cambiar de cuenta'),
            ),
          TextButton(
            onPressed: cancel,
            child: const Text('Cancelar invitación'),
          ),
        ],
      );
    }

    return JoinGroupPage(
      key: ValueKey(pending),
      repository: repository,
      user: user,
      initialCode: pending.code,
      canRedeem: sameSession,
      onCancel: cancel,
      onSwitchAccount: controller.busy ? null : controller.signOut,
      onAccepted: (_) async {
        await pendingInvitation.dismiss(pending);
        if (context.mounted && controller.user?.uid == user.uid) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ya formas parte del grupo.')),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, pendingInvitation]),
    builder: (context, child) => switch (controller.stage) {
      AuthStage.restoring => CenteredContent(
        child: Semantics(
          liveRegion: true,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BrandHeader(showTagline: false),
              Text('Comprobando tu sesión…'),
            ],
          ),
        ),
      ),
      AuthStage.sessionError => AuthFormFrame(
        title: 'No se pudo comprobar tu sesión.',
        icon: Icons.sync_problem_outlined,
        subtitle: 'Comprueba tu conexión y vuelve a intentarlo.',
        children: [
          FilledButton(
            onPressed: controller.restoreSession,
            child: const Text('Reintentar', textAlign: TextAlign.center),
          ),
        ],
      ),
      AuthStage.signedOut => _beforeVerification(
        _SignedOutFlow(
          controller: controller,
          pendingInvitation: pendingInvitation,
        ),
      ),
      AuthStage.verification => _beforeVerification(
        VerifyEmailPage(controller: controller),
      ),
      AuthStage.signedIn => _signedIn(context),
    },
  );
}

enum _PublicPage { signIn, register, reset }

class _SignedOutFlow extends StatefulWidget {
  const _SignedOutFlow({
    required this.controller,
    required this.pendingInvitation,
  });

  final AuthController controller;
  final PendingInvitationController pendingInvitation;

  @override
  State<_SignedOutFlow> createState() => _SignedOutFlowState();
}

class _SignedOutFlowState extends State<_SignedOutFlow> {
  _PublicPage _page = _PublicPage.signIn;

  void _show(_PublicPage page) {
    setState(() => _page = page);
    widget.controller.clearMessage();
  }

  void _google(String email) {
    final invitation = widget.pendingInvitation;
    final pending = invitation.value;
    if (widget.controller.requiresInvitation &&
        pending != null &&
        pending.code != null &&
        pending.uid == null) {
      widget.controller.clearMessage();
      showDialog<void>(
        context: context,
        builder: (_) => InvitedGoogleDialog(
          controller: widget.controller,
          invitation: invitation,
          pending: pending,
          initialEmail: email,
        ),
      );
    } else {
      widget.controller.signInWithGoogle(allowRedirect: invitation.canRedirect);
    }
  }

  @override
  Widget build(BuildContext context) => switch (_page) {
    _PublicPage.signIn => SignInPage(
      controller: widget.controller,
      onRegister: () => _show(_PublicPage.register),
      onReset: () => _show(_PublicPage.reset),
      onGoogle: _google,
    ),
    _PublicPage.register => RegisterPage(
      controller: widget.controller,
      pendingInvitation: widget.pendingInvitation,
      onBack: () => _show(_PublicPage.signIn),
    ),
    _PublicPage.reset => ResetPasswordPage(
      controller: widget.controller,
      onBack: () => _show(_PublicPage.signIn),
    ),
  };
}
