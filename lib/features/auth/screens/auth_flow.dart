import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/brand_header.dart';
import '../../../shared/widgets/centered_content.dart';
import '../../home/home_page.dart';
import '../controllers/auth_controller.dart';
import '../widgets/auth_form_frame.dart';
import 'register_page.dart';
import 'reset_password_page.dart';
import 'sign_in_page.dart';
import 'verify_email_page.dart';

class AuthFlow extends StatelessWidget {
  const AuthFlow({required this.controller, super.key});

  final AuthController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) => switch (controller.stage) {
      AuthStage.restoring => CenteredContent(
        child: Semantics(
          label: 'Comprobando sesión',
          child: const BrandHeader(),
        ),
      ),
      AuthStage.sessionError => AuthFormFrame(
        title: 'No se pudo comprobar tu sesión.',
        children: [
          FilledButton(
            onPressed: controller.restoreSession,
            child: const Text('Reintentar', textAlign: TextAlign.center),
          ),
        ],
      ),
      AuthStage.signedOut => _SignedOutFlow(controller: controller),
      AuthStage.verification => VerifyEmailPage(controller: controller),
      AuthStage.signedIn => HomePage(controller: controller),
    },
  );
}

enum _PublicPage { signIn, register, reset }

class _SignedOutFlow extends StatefulWidget {
  const _SignedOutFlow({required this.controller});

  final AuthController controller;

  @override
  State<_SignedOutFlow> createState() => _SignedOutFlowState();
}

class _SignedOutFlowState extends State<_SignedOutFlow> {
  _PublicPage _page = _PublicPage.signIn;

  void _show(_PublicPage page) {
    setState(() => _page = page);
    widget.controller.clearMessage();
  }

  @override
  Widget build(BuildContext context) => switch (_page) {
    _PublicPage.signIn => SignInPage(
      controller: widget.controller,
      onRegister: () => _show(_PublicPage.register),
      onReset: () => _show(_PublicPage.reset),
    ),
    _PublicPage.register => RegisterPage(
      controller: widget.controller,
      onBack: () => _show(_PublicPage.signIn),
    ),
    _PublicPage.reset => ResetPasswordPage(
      controller: widget.controller,
      onBack: () => _show(_PublicPage.signIn),
    ),
  };
}
