import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../app/toco_environment.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../auth/validators/auth_validators.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../../notifications/notification_repository.dart';
import '../models/group_invitation.dart';
import '../services/invitation_platform.dart';

class GroupInvitationsPage extends StatefulWidget {
  const GroupInvitationsPage({
    required this.repository,
    required this.groupId,
    required this.uid,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId;
  final String uid;

  @override
  State<GroupInvitationsPage> createState() => _GroupInvitationsPageState();
}

class _GroupInvitationsPageState extends State<GroupInvitationsPage>
    with WorkspaceAction<GroupInvitationsPage> {
  late Future<List<GroupInvitation>> _items = _load();

  Future<List<GroupInvitation>> _load() =>
      widget.repository.listInvitations(widget.groupId);

  void _refresh() {
    final next = _load();
    setState(() {
      _items = next;
    });
  }

  void _create() => act(() async {
    await widget.repository.createInvitation(widget.groupId, widget.uid);
    if (mounted) _refresh();
  });

  Future<void> _inviteAccount(NotificationRepository notifications) async {
    final form = GlobalKey<FormState>();
    var email = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Invitar por correo'),
        scrollable: true,
        content: Form(
          key: form,
          child: TextFormField(
            decoration: workspaceField('Correo electrónico'),
            keyboardType: TextInputType.emailAddress,
            onChanged: (value) => email = value.trim(),
            validator: AuthValidators.email,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() == true) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Enviar invitación'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await act(() async {
      await notifications.invite(widget.groupId, email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Si el correo corresponde a una cuenta verificada de Tocó, recibirá la invitación en su campana.',
            ),
          ),
        );
      }
    });
  }

  void _revoke(String code) => act(() async {
    await widget.repository.revokeInvitation(code);
    if (mounted) _refresh();
  });

  Uri _link(String code) => InvitationCode.link(
    kIsWeb && !useProductionFirebase ? Uri.base : Uri.https(tocoWebHost, '/'),
    code,
  );

  Future<void> _copy(String text, String confirmation) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(confirmation)));
    }
  }

  Future<void> _share(String code) async {
    final link = _link(code);
    if (!await shareInvitation(link)) {
      await _copy(link.toString(), 'Enlace copiado para compartir.');
    }
  }

  Widget _card(GroupInvitation invite) => WorkspaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const TocoIconBadge(icon: Icons.link),
            const SizedBox(width: TocoSpace.md),
            Flexible(
              child: TocoStatusBadge(
                invite.label,
                color: invite.canAccept
                    ? TocoPalette.success
                    : TocoPalette.muted,
                background: invite.canAccept
                    ? TocoPalette.successSoft
                    : TocoPalette.ivory,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SelectableText(invite.code),
        ),
        Text(
          'Vence el ${MaterialLocalizations.of(context).formatFullDate(invite.expiresAt)}',
        ),
        if (invite.canAccept)
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => act(() => _copy(invite.code, 'Código copiado.')),
                child: const Text('Copiar código'),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => act(
                        () => _copy(
                          _link(invite.code).toString(),
                          'Enlace copiado.',
                        ),
                      ),
                child: const Text('Copiar enlace'),
              ),
              TextButton(
                onPressed: busy ? null : () => act(() => _share(invite.code)),
                child: const Text('Compartir'),
              ),
            ],
          ),
        if (invite.status == InvitationStatus.active)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: TocoPalette.error),
            onPressed: busy ? null : () => _revoke(invite.code),
            child: const Text('Revocar'),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: 'Invitaciones',
    children: [
      const WorkspaceCard(
        tint: TocoPalette.ivory,
        child: Text(
          'Cada invitación sirve una sola vez. Los códigos nuevos vencen en 24 horas.',
        ),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: busy ? null : _create,
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Generar invitación'),
      ),
      if (widget.repository case final NotificationWorkspace repository)
        OutlinedButton.icon(
          onPressed: busy
              ? null
              : () => _inviteAccount(repository.notifications),
          icon: const Icon(Icons.mail_outline),
          label: const Text('Invitar a una cuenta de Tocó'),
        ),
      WorkspaceNotice(message: failure, busy: busy),
      const WorkspaceHeading('Invitaciones del grupo'),
      FutureBuilder<List<GroupInvitation>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const WorkspaceNotice(busy: true);
          }
          if (snapshot.hasError) {
            return WorkspaceNotice(
              message: workspaceMessage(snapshot.error!),
              onRetry: _refresh,
            );
          }
          if (snapshot.data!.isEmpty) {
            return const TocoEmptyState(
              icon: Icons.link,
              title: 'Aún no has generado invitaciones.',
              message: 'Genera un enlace para invitar a otra persona al grupo.',
            );
          }
          return Column(children: snapshot.data!.map(_card).toList());
        },
      ),
      TextButton(
        onPressed: busy ? null : _refresh,
        child: const Text('Actualizar invitaciones'),
      ),
    ],
  );
}
