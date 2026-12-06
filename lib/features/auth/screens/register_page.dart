import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../controllers/auth_controller.dart';
import '../validators/auth_validators.dart';
import '../widgets/auth_fields.dart';
import '../widgets/auth_form_frame.dart';
import '../widgets/auth_link.dart';
import '../widgets/auth_notices.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({
    required this.controller,
    required this.onBack,
    super.key,
  });

  final AuthController controller;
  final VoidCallback onBack;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();

  void _submit() {
    if (widget.controller.busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    widget.controller.register(_name.text, _email.text, _password.text);
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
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
          title: 'Las mejores sorpresas comienzan contigo',
          subtitle: 'Crea tu cuenta para empezar.',
          children: [
            NameField(controller: _name),
            const SizedBox(height: TocoSpace.lg),
            EmailField(controller: _email),
            const SizedBox(height: TocoSpace.lg),
            PasswordField(
              controller: _password,
              label: 'Contraseña',
              isNew: true,
              helper: AuthValidators.passwordRequirements,
              validator: AuthValidators.newPassword,
            ),
            const SizedBox(height: TocoSpace.lg),
            PasswordField(
              controller: _confirmation,
              label: 'Confirma tu contraseña',
              isNew: true,
              validator: (value) =>
                  AuthValidators.confirmation(value, _password.text),
              onSubmitted: _submit,
            ),
            const SizedBox(height: TocoSpace.xl),
            AuthNotices(message: controller.message, busy: busy),
            FilledButton(
              onPressed: busy ? null : _submit,
              child: const Text('Crear cuenta', textAlign: TextAlign.center),
            ),
            AuthLink(
              label: 'Volver al inicio de sesión',
              onPressed: busy ? null : widget.onBack,
            ),
          ],
        ),
      ),
    );
  }
}
