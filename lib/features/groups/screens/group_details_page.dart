import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../../auth/models/auth_user.dart';
import '../../dependents/screens/group_dependents_section.dart';
import '../../exchanges/models/gift_exchange.dart';
import '../../exchanges/screens/exchange_details_page.dart';
import '../../exchanges/screens/exchange_form_page.dart';
import '../../exchanges/widgets/exchange_card.dart';
import '../../invitations/screens/group_invitations_page.dart';
import '../models/family_group.dart';
import '../repositories/workspace_repository.dart';
import 'group_form_page.dart';

class GroupDetailsPage extends StatefulWidget {
  const GroupDetailsPage({
    required this.repository,
    required this.groupId,
    required this.user,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId;
  final AuthUser user;

  @override
  State<GroupDetailsPage> createState() => _GroupDetailsPageState();
}

class _GroupDetailsPageState extends State<GroupDetailsPage>
    with WorkspaceAction<GroupDetailsPage> {
  late Future<(GroupDetails, List<GiftExchange>)> _details = _load();

  Future<(GroupDetails, List<GiftExchange>)> _load() async {
    final detail = await widget.repository.groupDetails(
      widget.groupId,
      widget.user.uid,
    );
    return (detail, await widget.repository.listExchanges(widget.groupId));
  }

  void _reload() {
    final next = _load();
    setState(() {
      _details = next;
    });
  }

  Future<void> _edit(FamilyGroup group) async {
    final changed = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => GroupFormPage(
          repository: widget.repository,
          user: widget.user,
          existing: group,
        ),
      ),
    );
    if (changed != null && mounted) _reload();
  }

  Future<void> _newExchange() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExchangeFormPage(
          repository: widget.repository,
          groupId: widget.groupId,
          creatorUid: widget.user.uid,
        ),
      ),
    );
    if (changed == true && mounted) _reload();
  }

  Future<void> _openExchange(GiftExchange exchange) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExchangeDetailsPage(
          repository: widget.repository,
          groupId: widget.groupId,
          exchangeId: exchange.id,
          uid: widget.user.uid,
        ),
      ),
    );
    if (mounted) _reload();
  }

  void _invitations() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GroupInvitationsPage(
          repository: widget.repository,
          groupId: widget.groupId,
          uid: widget.user.uid,
        ),
      ),
    );
  }

  Future<void> _leave() async {
    final accepted = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('¿Abandonar el grupo?'),
        content: const Text(
          'Para volver a entrar necesitarás otra invitación.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Abandonar'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    await act(() async {
      await widget.repository.leaveGroup(widget.groupId, widget.user.uid);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    });
  }

  Widget _member(GroupMember member, GroupRole viewer) {
    final canEdit = viewer == GroupRole.owner && member.role != GroupRole.owner;
    return WorkspaceCard(
      child: Row(
        children: [
          Icon(
            member.role.canManage
                ? Icons.verified_user_outlined
                : Icons.person_outline,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(member.displayName), Text(member.role.label)],
            ),
          ),
          if (canEdit)
            PopupMenuButton<GroupRole>(
              tooltip: 'Cambiar rol de ${member.displayName}',
              enabled: !busy,
              onSelected: (role) => act(() async {
                await widget.repository.changeRole(
                  widget.groupId,
                  member.uid,
                  role,
                );
                if (mounted) _reload();
              }),
              itemBuilder: (context) => [
                for (final role in [GroupRole.member, GroupRole.admin])
                  PopupMenuItem(
                    value: role,
                    enabled: member.role != role,
                    child: Text(role.label),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  List<Widget> _body(GroupDetails detail, List<GiftExchange> exchanges) {
    final role = detail.role;
    return [
      WorkspaceHeading(detail.group.name),
      if (detail.group.description.isNotEmpty) Text(detail.group.description),
      const SizedBox(height: 12),
      if (role.canManage)
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: busy ? null : _invitations,
              child: const Text('Invitar integrantes'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => _edit(detail.group),
              child: const Text('Editar grupo'),
            ),
          ],
        ),
      WorkspaceNotice(message: failure, busy: busy),
      WorkspaceHeading('Integrantes (${detail.members.length})'),
      ...detail.members.map((member) => _member(member, role)),
      if (widget.repository.dependents case final repository?)
        GroupDependentsSection(
          repository: repository,
          groupId: detail.group.id,
        ),
      const WorkspaceHeading('Intercambios'),
      if (role.canManage)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            onPressed: busy ? null : _newExchange,
            icon: const Icon(Icons.add),
            label: const Text('Crear intercambio'),
          ),
        ),
      const SizedBox(height: 12),
      if (exchanges.isEmpty)
        const Text('Este grupo todavía no tiene intercambios.'),
      ...exchanges.map(
        (exchange) => ExchangeCard(
          exchange: exchange,
          onOpen: busy ? null : () => _openExchange(exchange),
          onAdvance: role.canManage && exchange.status.next != null && !busy
              ? () => act(() async {
                  await widget.repository.advanceExchange(
                    widget.groupId,
                    exchange,
                  );
                  if (mounted) _reload();
                })
              : null,
        ),
      ),
      if (role != GroupRole.owner)
        TextButton(
          onPressed: busy ? null : _leave,
          child: const Text('Abandonar grupo'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<(GroupDetails, List<GiftExchange>)>(
        future: _details,
        builder: (context, snapshot) => WorkspacePage(
          title: 'Detalle del grupo',
          children: [
            if (snapshot.connectionState != ConnectionState.done)
              const WorkspaceNotice(busy: true)
            else if (snapshot.hasError)
              WorkspaceNotice(
                message: workspaceMessage(snapshot.error!),
                onRetry: _reload,
              )
            else
              ..._body(snapshot.data!.$1, snapshot.data!.$2),
          ],
        ),
      );
}
