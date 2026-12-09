import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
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
    required this.onGoogle,
    super.key,
  });

  final AuthController controller;
  final VoidCallback onRegister;
  final VoidCallback onReset;
  final ValueChanged<String> onGoogle;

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
          title: '¡Qué gusto verte!',
          subtitle: 'Inicia sesión para organizar tus intercambios.',
          children: [
            EmailField(controller: _email),
            const SizedBox(height: TocoSpace.lg),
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
            Padding(
              padding: const EdgeInsets.symmetric(vertical: TocoSpace.lg),
              child: Row(
                children: [
                  const Expanded(child: Divider()),
                  Expanded(
                    flex: 4,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TocoSpace.sm,
                      ),
                      child: Text(
                        'o continúa con',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: TocoPalette.muted),
                      ),
                    ),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => widget.onGoogle(_email.text.trim()),
              style: OutlinedButton.styleFrom(
                backgroundColor: TocoPalette.white,
                foregroundColor: const Color(0xFF1F1F1F),
                side: const BorderSide(color: Color(0xFF747775)),
                padding: const EdgeInsets.symmetric(
                  horizontal: TocoSpace.md,
                  vertical: TocoSpace.sm,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Official "G" from the locally cached Google Play services SDK.
                  Image.asset(
                    'assets/images/google_sign_in.png',
                    width: 18,
                    height: 18,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: TocoSpace.md),
                  const Flexible(
                    child: Text(
                      'Continuar con Google',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: TocoSpace.sm),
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
