import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../invitations/services/pending_invitation.dart';
import '../controllers/auth_controller.dart';
import 'auth_fields.dart';
import 'auth_notices.dart';

class InvitedGoogleDialog extends StatefulWidget {
  const InvitedGoogleDialog({
    required this.controller,
    required this.invitation,
    required this.pending,
    required this.initialEmail,
    super.key,
  });

  final AuthController controller;
  final PendingInvitationController invitation;
  final PendingInvitation pending;
  final String initialEmail;

  @override
  State<InvitedGoogleDialog> createState() => _InvitedGoogleDialogState();
}

class _InvitedGoogleDialogState extends State<InvitedGoogleDialog> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  String? _preparedEmail;

  Future<void> _prepare() async {
    if (!_form.currentState!.validate()) return;
    final email = _email.text.trim();
    if (await widget.controller.prepareRegistration(
          widget.pending.code!,
          email,
        ) &&
        mounted &&
        widget.invitation.value == widget.pending &&
        email == _email.text.trim()) {
      setState(() => _preparedEmail = email);
    }
  }

  void _continue({String? email}) {
    final controller = widget.controller;
    final allowRedirect = widget.invitation.canRedirect;
    Navigator.of(context).pop();
    controller.signInWithGoogle(emailHint: email, allowRedirect: allowRedirect);
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.controller,
      widget.invitation,
      _email,
    ]),
    builder: (context, _) {
      final busy = widget.controller.busy;
      final current = widget.invitation.value == widget.pending;
      final prepared = current && _preparedEmail == _email.text.trim();
      return AlertDialog(
        scrollable: true,
        title: const Text('Continuar con la invitación'),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Si es tu primera vez en Tocó, indica el correo que usarás con Google.',
              ),
              const SizedBox(height: TocoSpace.lg),
              EmailField(controller: _email),
              const SizedBox(height: TocoSpace.lg),
              AuthNotices(
                message: current ? widget.controller.message : 'La invitación cambió. Cierra este cuadro y vuelve a intentarlo.',
                busy: busy,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: busy ? null : () => _continue(),
            child: const Text('Ya tengo cuenta'),
          ),
          FilledButton(
            onPressed: busy || !current
                ? null
                : prepared
                ? () => _continue(email: _preparedEmail)
                : _prepare,
            child: Text(
              prepared
                  ? 'Continuar con Google'
                  : 'Validar invitación para Google',
            ),
          ),
        ],
      );
    },
  );
}
