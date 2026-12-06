import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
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
      icon: Icons.mark_email_unread_outlined,
      subtitle: controller.verificationSent
          ? 'Enviamos un enlace de verificación a:'
          : 'Busca el enlace de verificación en tu correo:',
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: TocoPalette.goldSoft,
            borderRadius: BorderRadius.circular(TocoRadius.control),
          ),
          child: Padding(
            padding: const EdgeInsets.all(TocoSpace.md),
            child: SelectableText(
              controller.user!.email,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: TocoPalette.goldInk),
            ),
          ),
        ),
        const SizedBox(height: TocoSpace.xl),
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
