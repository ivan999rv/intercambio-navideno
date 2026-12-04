import 'package:material_ui/material_ui.dart';

import '../auth/controllers/auth_controller.dart';
import '../auth/models/user_profile.dart';
import '../auth/widgets/auth_form_frame.dart';
import '../auth/widgets/auth_link.dart';
import '../auth/widgets/auth_notices.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({required this.controller, super.key});

  final AuthController controller;

  @override
  Widget build(BuildContext context) {
    final user = controller.user!;
    final name = user.displayName?.trim();
    final title = name == null || name.isEmpty ? '¡Hola!' : '¡Hola, $name!';
    final photoUrl = UserProfile.httpsPhotoUrl(user.photoUrl);
    return AuthFormFrame(
      title: title,
      children: [
        if (photoUrl != null)
          Center(
            child: ClipOval(
              child: Image.network(
                photoUrl,
                width: 72,
                height: 72,
                fit: BoxFit.cover,
                semanticLabel: 'Foto de perfil',
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                errorBuilder: (context, error, stack) =>
                    const SizedBox.shrink(),
              ),
            ),
          ),
        const Text(
          'Te damos la bienvenida a Tocó.',
          textAlign: TextAlign.center,
        ),
        if (user.email.isNotEmpty)
          Text(user.email, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        AuthNotices(message: controller.message, busy: controller.busy),
        if (controller.profileMessage case final message?) ...[
          AuthNotices(message: message, busy: controller.savingProfile),
          AuthLink(
            label: 'Reintentar guardar perfil',
            onPressed: controller.savingProfile ? null : controller.syncProfile,
          ),
        ],
        OutlinedButton(
          onPressed: controller.busy ? null : controller.signOut,
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
          child: const Text('Cerrar sesión', textAlign: TextAlign.center),
        ),
      ],
    );
  }
}
