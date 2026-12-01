import 'package:material_ui/material_ui.dart';

import '../controllers/auth_controller.dart';
import '../widgets/auth_fields.dart';
import '../widgets/auth_form_frame.dart';
import '../widgets/auth_link.dart';
import '../widgets/auth_notices.dart';

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({
    required this.controller,
    required this.onBack,
    super.key,
  });

  final AuthController controller;
  final VoidCallback onBack;

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _sent = false;

  Future<void> _submit() async {
    if (_sent || widget.controller.busy || !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    final sent = await widget.controller.resetPassword(_email.text);
    if (sent && mounted) setState(() => _sent = true);
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final busy = controller.busy;
    return Form(
      key: _form,
      child: AuthFormFrame(
        title: 'Recupera tu contraseña',
        children: [
          if (_sent)
            const AuthNotices(
              message: 'Si hay una cuenta con ese correo, recibirás un enlace para cambiar tu contraseña.',
            )
          else ...[
            EmailField(controller: _email, onSubmitted: _submit),
            const SizedBox(height: 20),
            AuthNotices(message: controller.message, busy: busy),
            FilledButton(
              onPressed: busy ? null : _submit,
              child: const Text('Enviar enlace', textAlign: TextAlign.center),
            ),
          ],
          AuthLink(
            label: 'Volver al inicio de sesión',
            onPressed: busy ? null : widget.onBack,
          ),
        ],
      ),
    );
  }
}
