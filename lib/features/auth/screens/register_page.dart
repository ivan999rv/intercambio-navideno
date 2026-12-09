import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../invitations/models/group_invitation.dart';
import '../../invitations/services/pending_invitation.dart';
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
    this.pendingInvitation,
    super.key,
  });

  final AuthController controller;
  final VoidCallback onBack;
  final PendingInvitationController? pendingInvitation;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  late final _invitation = TextEditingController(
    text: widget.pendingInvitation?.value?.code,
  );
  String? _invitationError;
  (String, String)? _google;

  Future<void> _submit() async {
    if (widget.controller.busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final name = _name.text;
    final email = _email.text;
    final password = _password.text;
    if (widget.controller.requiresInvitation && !await _verify(email)) return;
    if (mounted) await widget.controller.register(name, email, password);
  }

  Future<bool> _verify(String email) async {
    final code = InvitationCode.normalize(_invitation.text);
    final error = AuthValidators.email(email);
    setState(
      () => _invitationError = code == null
          ? 'Introduce un código de invitación válido.'
          : error,
    );
    if (code == null || error != null) return false;
    final valid = await widget.controller.prepareRegistration(code, email);
    if (valid && mounted) await widget.pendingInvitation?.captureCode(code);
    return valid;
  }

  Future<void> _prepareGoogle() async {
    final email = _email.text.trim();
    final code = _invitation.text;
    if (await _verify(email) &&
        mounted &&
        email == _email.text.trim() &&
        code == _invitation.text) {
      setState(() => _google = (email, code));
    }
  }

  Future<void> _continueGoogle(String email) async {
    final success = await widget.controller.signInWithGoogle(
      emailHint: email,
      allowRedirect: widget.pendingInvitation?.canRedirect ?? true,
    );
    if (!success && mounted) setState(() => _google = null);
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    _invitation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final busy = controller.busy;
    final prepared = _google == (_email.text.trim(), _invitation.text);
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Form(
        key: _form,
        child: AuthFormFrame(
          title: 'Las mejores sorpresas comienzan contigo',
          subtitle: 'Crea tu cuenta para empezar.',
          children: [
            if (controller.requiresInvitation) ...[
              TextFormField(
                controller: _invitation,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Código de invitación',
                ),
                validator: (value) =>
                    InvitationCode.normalize(value ?? '') == null
                    ? 'Necesitas una invitación válida.'
                    : null,
                onChanged: (_) => setState(() => _google = null),
              ),
              if (_invitationError case final message?) Text(message),
              const SizedBox(height: TocoSpace.lg),
            ],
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
            if (controller.requiresInvitation)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () {
                        if (prepared &&
                            _google == (_email.text.trim(), _invitation.text)) {
                          _continueGoogle(_email.text.trim());
                        } else {
                          _prepareGoogle();
                        }
                      },
                child: Text(
                  prepared
                      ? 'Continuar con Google'
                      : 'Validar invitación para Google',
                ),
              )
            else
              OutlinedButton(
                onPressed: busy ? null : () => _continueGoogle(_email.text),
                child: const Text('Continuar con Google'),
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
