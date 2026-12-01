import 'package:material_ui/material_ui.dart';

import '../controllers/auth_controller.dart';
import '../validators/auth_validators.dart';
import '../widgets/auth_fields.dart';
import '../widgets/auth_form_frame.dart';
import '../widgets/auth_link.dart';
import '../widgets/auth_notices.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({
    required this.controller,
    required this.onRegister,
    required this.onReset,
    super.key,
  });

  final AuthController controller;
  final VoidCallback onRegister;
  final VoidCallback onReset;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  void _submit() {
    if (widget.controller.busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    widget.controller.signIn(_email.text, _password.text);
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final busy = controller.busy;
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Form(
        key: _form,
        child: AuthFormFrame(
          title: '¡Bienvenido!',
          showTagline: true,
          children: [
            EmailField(controller: _email),
            const SizedBox(height: 16),
            PasswordField(
              controller: _password,
              label: 'Contraseña',
              validator: AuthValidators.existingPassword,
              onSubmitted: _submit,
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AuthLink(
                label: '¿Olvidaste tu contraseña?',
                onPressed: busy ? null : widget.onReset,
              ),
            ),
            AuthNotices(message: controller.message, busy: busy),
            FilledButton(
              onPressed: busy ? null : _submit,
              child: const Text('Iniciar sesión', textAlign: TextAlign.center),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  Expanded(child: Divider()),
                  Expanded(
                    flex: 3,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'o continúa con',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: busy ? null : controller.signInWithGoogle,
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
              child: const Text(
                'Continuar con Google',
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            AuthLink(
              label: '¿No tienes cuenta? Regístrate',
              onPressed: busy ? null : widget.onRegister,
            ),
          ],
        ),
      ),
    );
  }
}
