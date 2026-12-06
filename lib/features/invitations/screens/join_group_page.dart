import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../auth/models/auth_user.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../models/group_invitation.dart';

class JoinGroupPage extends StatefulWidget {
  const JoinGroupPage({
    required this.repository,
    required this.user,
    required this.canRedeem,
    this.initialCode,
    this.onAccepted,
    this.onCancel,
    this.onSwitchAccount,
    super.key,
  });

  final WorkspaceRepository repository;
  final AuthUser user;
  final bool Function() canRedeem;
  final String? initialCode;
  final Future<void> Function(String code)? onAccepted;
  final VoidCallback? onCancel;
  final VoidCallback? onSwitchAccount;

  @override
  State<JoinGroupPage> createState() => _JoinGroupPageState();
}

class _JoinGroupPageState extends State<JoinGroupPage>
    with WorkspaceAction<JoinGroupPage> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.initialCode);
  GroupInvitation? _invitation;

  @override
  void initState() {
    super.initState();
    if (widget.initialCode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _review();
      });
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _review() {
    if (busy || !widget.canRedeem()) return;
    final initial = widget.initialCode;
    if (initial == null && !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final code = initial ?? InvitationCode.normalize(_code.text)!;
    act(() async {
      final invitation = await widget.repository.checkInvitation(code);
      if (mounted) setState(() => _invitation = invitation);
    });
  }

  void _accept() {
    final invite = _invitation;
    if (invite == null || !widget.canRedeem()) return;
    final accepted = widget.onAccepted;
    act(() async {
      await widget.repository.checkInvitation(invite.code);
      if (!mounted || !widget.canRedeem()) return;
      await widget.repository.redeemInvitation(invite.code, widget.user);
      if (accepted != null) {
        await accepted(invite.code);
      } else if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(invite.code);
      }
    });
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: 'Unirme a un grupo',
    wrapTitle: true,
    maxWidth: 540,
    children: [
      if (widget.initialCode == null)
        WorkspaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TocoIconBadge(icon: Icons.link),
              const SizedBox(height: TocoSpace.md),
              Form(
                key: _form,
                child: TextFormField(
                  controller: _code,
                  enabled: !busy,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: workspaceField('Código de invitación'),
                  validator: (value) =>
                      InvitationCode.normalize(value ?? '') == null
                      ? 'Escribe el código de 26 caracteres.'
                      : null,
                  onChanged: (_) => setState(() {
                    _invitation = null;
                    failure = null;
                  }),
                  onFieldSubmitted: (_) => _review(),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 12),
      WorkspaceNotice(message: failure, busy: busy),
      if (_invitation == null)
        FilledButton(
          onPressed: busy ? null : _review,
          child: const Text('Revisar código'),
        )
      else ...[
        WorkspaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TocoIconBadge(icon: Icons.mark_email_read_outlined),
              const SizedBox(height: TocoSpace.md),
              Text(
                'Confirma tu invitación',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: TocoSpace.sm),
              const Text(
                'Al aceptar, te unirás al grupo y el código quedará utilizado.',
              ),
              if (widget.initialCode != null) ...[
                const SizedBox(height: TocoSpace.sm),
                Text('Cuenta: ${widget.user.email}'),
              ],
            ],
          ),
        ),
        FilledButton(
          onPressed: busy ? null : _accept,
          child: const Text('Aceptar invitación'),
        ),
      ],
      if (widget.onSwitchAccount != null)
        TextButton(
          onPressed: busy ? null : widget.onSwitchAccount,
          child: const Text('Cambiar de cuenta'),
        ),
      if (widget.onCancel != null)
        TextButton(
          onPressed: busy ? null : widget.onCancel,
          child: const Text('Cancelar invitación'),
        ),
    ],
  );
}
