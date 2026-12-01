import 'package:material_ui/material_ui.dart';

import '../controllers/auth_controller.dart';
import '../widgets/auth_form_frame.dart';
import '../widgets/auth_link.dart';
import '../widgets/auth_notices.dart';

class VerifyEmailPage extends StatelessWidget {
  const VerifyEmailPage({required this.controller, super.key});

  final AuthController controller;

  @override
  Widget build(BuildContext context) {
    final busy = controller.busy;
    final remaining = controller.resendSeconds;
    return AuthFormFrame(
      title: 'Verifica tu correo',
      children: [
        Text(
          controller.verificationSent
              ? 'Enviamos un enlace de verificación a:'
              : 'Busca el enlace de verificación en tu correo:',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        SelectableText(
          controller.user!.email,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 20),
        AuthNotices(message: controller.message, busy: busy),
        FilledButton(
          onPressed: busy ? null : controller.checkVerification,
          child: const Text(
            'Ya verifiqué mi correo',
            textAlign: TextAlign.center,
          ),
        ),
        AuthLink(
          label: remaining > 0
              ? 'Reenviar correo en $remaining s'
              : 'Reenviar correo',
          onPressed: busy || remaining > 0 ? null : controller.resend,
        ),
        AuthLink(
          label: 'Cerrar sesión',
          onPressed: busy ? null : controller.signOut,
        ),
      ],
    );
  }
}
