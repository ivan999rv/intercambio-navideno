import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../auth/models/auth_user.dart';
import '../../dependents/models/dependent_profile.dart';
import '../../dependents/screens/family_section.dart';
import '../../dependents/screens/group_dependents_section.dart';
import '../../exchanges/models/gift_exchange.dart';
import '../../exchanges/screens/exchange_details_page.dart';
import '../../exchanges/screens/exchange_form_page.dart';
import '../../exchanges/widgets/exchange_card.dart';
import '../../invitations/screens/group_invitations_page.dart';
import '../../inclusion/inclusion_pages.dart';
import '../../inclusion/inclusion_repository.dart';
import '../models/family_group.dart';
import '../repositories/workspace_repository.dart';
import '../widgets/group_role_badge.dart';
import 'group_form_page.dart';

enum _MemberAction { promote, demote, grant, revoke }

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
  late Future<AsyncSnapshot<List<LinkedParticipant>>> _directory =
      _loadDirectory();
  late final _pending = widget.repository.inclusion?.watchPending(
    widget.groupId,
  );
  late final _access = widget.repository.watchGroupAccess(
    widget.groupId,
    widget.user.uid,
  );
  StreamSubscription<void>? _updates;
  int _historySize = exchangePageSize;
  late Stream<ExchangePage<GiftExchange>>? _history = _page();

  Stream<ExchangePage<GiftExchange>>? _page() => switch (widget.repository) {
    final PagedExchangeWorkspace repository => repository.watchGroupExchanges(
      widget.groupId,
      _historySize,
    ),
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    if (widget.repository case final LiveWorkspaceRepository live) {
      _updates = live.watchGroupChanges(widget.groupId).listen((_) {
        if (mounted && !busy) _reload();
      }, onError: (Object _) {});
    }
  }

  @override
  void dispose() {
    unawaited(_updates?.cancel());
    super.dispose();
  }

  Future<(GroupDetails, List<GiftExchange>)> _load() async {
    final detail = await widget.repository.groupDetails(
      widget.groupId,
      widget.user.uid,
    );
    return (
      detail,
      widget.repository is PagedExchangeWorkspace
          ? const <GiftExchange>[]
          : await widget.repository.listExchanges(widget.groupId),
    );
  }

  Future<AsyncSnapshot<List<LinkedParticipant>>> _loadDirectory() async {
    try {
      final people = await widget.repository.dependents?.listGroupParticipants(
        widget.groupId,
      );
      return AsyncSnapshot.withData(ConnectionState.done, people ?? []);
    } catch (error, stack) {
      return AsyncSnapshot.withError(ConnectionState.done, error, stack);
    }
  }

  void _reload() {
    final next = _load();
    setState(() {
      _details = next;
      _directory = _loadDirectory();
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

  Future<void> _newExchange(String groupName) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExchangeFormPage(
          repository: widget.repository,
          groupId: widget.groupId,
          creatorUid: widget.user.uid,
          groupName: groupName,
        ),
      ),
    );
    if (changed == true && mounted) _reload();
  }

  Future<void> _linkPerson() async {
    final workspace = widget.repository;
    final uid = widget.user.uid;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DependentsPage(
          repository: workspace.dependents!,
          uid: uid,
          loadGroups: () => workspace.listGroups(uid),
          personalProfiles: workspace.personalProfiles,
          inclusion: workspace.inclusion,
          initialGroupId: widget.groupId,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openRequests() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GroupRequestsPage(
          repository: widget.repository.inclusion!,
          groupId: widget.groupId,
          uid: widget.user.uid,
        ),
      ),
    );
    if (mounted) _reload();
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

  Future<void> _confirmAccess(GroupMember member, _MemberAction action) async {
    final (title, message) = switch (action) {
      _MemberAction.promote => (
        'Designar administrador',
        '¿Permitir a ${member.displayName} administrar este grupo y sus intercambios?',
      ),
      _MemberAction.demote => (
        'Retirar administración',
        '${member.displayName} seguirá como integrante. También perderá su permiso de consulta de asignaciones si lo tiene.',
      ),
      _MemberAction.grant => (
        'Autorizar consulta de asignaciones',
        '${member.displayName} podrá consultar quién le regala a quién después de verificar su identidad.',
      ),
      _MemberAction.revoke => (
        'Retirar consulta de asignaciones',
        '${member.displayName} conservará su rol de administrador. Ya no podrá consultar las asignaciones del grupo.',
      ),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await act(() async {
      switch (action) {
        case _MemberAction.promote:
        case _MemberAction.demote:
          await widget.repository.changeRole(
            widget.groupId,
            member.uid,
            action == _MemberAction.promote
                ? GroupRole.admin
                : GroupRole.member,
          );
        case _MemberAction.grant:
        case _MemberAction.revoke:
          await widget.repository.changeDrawPermission(
            widget.groupId,
            member.uid,
            action == _MemberAction.grant,
          );
      }
      if (mounted) _reload();
    });
  }

  Widget? _memberAction(GroupMember member, GroupRole viewer) {
    if (viewer != GroupRole.owner || member.role == GroupRole.owner) {
      return null;
    }
    final admin = member.role == GroupRole.admin;
    return WorkspaceMenu<_MemberAction>(
      label: 'Administrar permisos de ${member.displayName}',
      enabled: !busy,
      onSelected: (action) => _confirmAccess(member, action),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: admin ? _MemberAction.demote : _MemberAction.promote,
          child: Text(
            admin ? 'Retirar administración' : 'Designar administrador',
          ),
        ),
        if (admin)
          PopupMenuItem(
            value: member.canRevealDraw
                ? _MemberAction.revoke
                : _MemberAction.grant,
            child: Text(
              member.canRevealDraw
                  ? 'Retirar consulta de asignaciones'
                  : 'Autorizar consulta de asignaciones',
            ),
          ),
      ],
    );
  }

  Widget _presentation(GroupDetails detail, int? total) => DecoratedBox(
    decoration: const BoxDecoration(
      color: TocoPalette.cherry,
      borderRadius: BorderRadius.all(Radius.circular(TocoRadius.feature)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(TocoSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: TocoIconBadge(
              icon: Icons.groups_outlined,
              color: TocoPalette.goldSoft,
              background: TocoPalette.cherryDeep,
            ),
          ),
          const SizedBox(height: TocoSpace.md),
          Text(
            detail.group.name,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(color: TocoPalette.white),
          ),
          if (detail.group.description.isNotEmpty) ...[
            const SizedBox(height: TocoSpace.sm),
            Text(
              detail.group.description,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: TocoPalette.white),
            ),
          ],
          const SizedBox(height: TocoSpace.lg),
          const Divider(height: 1, color: TocoPalette.gold),
          const SizedBox(height: TocoSpace.md),
          Wrap(
            spacing: TocoSpace.md,
            runSpacing: TocoSpace.sm,
            children: [
              StreamBuilder<GroupAccess?>(
                stream: _access,
                builder: (context, access) => GroupRoleBadge(
                  access.data?.role ?? detail.role,
                  ownRole: true,
                  canRevealDraw: access.data?.canRevealDraw == true,
                ),
              ),
              if (total != null)
                TocoStatusBadge(
                  total == 1 ? '1 persona activa' : '$total personas activas',
                  color: TocoPalette.white,
                  background: TocoPalette.cherryDeep,
                ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _actions(GroupDetails detail) => StreamBuilder<List<InclusionRequest>>(
    stream: detail.role.canManage ? _pending : null,
    builder: (context, snapshot) => LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final columns = switch (constraints.maxWidth / scale) {
          >= 752 => 4,
          >= 304 => 2,
          _ => 1,
        };
        final labelLines = columns == 1 ? 1 : 2;
        return TocoActionGrid(
          maxColumns: columns,
          children: [
            if (detail.role.canManage)
              TocoActionButton(
                icon: Icons.mail_outline,
                label: 'Invitar integrantes',
                labelLines: labelLines,
                primary: true,
                onPressed: busy ? null : _invitations,
              ),
            if (widget.repository.dependents != null &&
                widget.repository.inclusion != null)
              TocoActionButton(
                icon: Icons.person_add_outlined,
                label: 'Vincular persona',
                labelLines: labelLines,
                primary: !detail.role.canManage,
                onPressed: busy ? null : _linkPerson,
              ),
            if (detail.role.canManage && _pending != null)
              TocoActionButton(
                icon: Icons.inbox_outlined,
                label: snapshot.hasData
                    ? 'Solicitudes pendientes (${snapshot.data!.length})'
                    : 'Solicitudes pendientes',
                labelLines: labelLines,
                onPressed: busy ? null : _openRequests,
              ),
            if (detail.role.canManage)
              TocoActionButton(
                icon: Icons.edit_outlined,
                label: 'Editar grupo',
                labelLines: labelLines,
                onPressed: busy ? null : () => _edit(detail.group),
              ),
          ],
        );
      },
    ),
  );

  List<Widget> _body(
    GroupDetails detail,
    List<GiftExchange> exchanges,
    AsyncSnapshot<List<LinkedParticipant>> directory, {
    Widget? historyControl,
  }) {
    final role = detail.role;
    final members = {for (final member in detail.members) member.uid: member};
    final linked = {
      for (final link in directory.data ?? const <LinkedParticipant>[])
        if (members.containsKey(link.guardianUid))
          (link.guardianUid, link.dependentId): link,
    };
    final total = directory.hasData ? members.length + linked.length : null;
    final create = role.canManage
        ? TocoActionButton(
            icon: Icons.add,
            label: 'Crear intercambio',
            primary: true,
            onPressed: busy ? null : () => _newExchange(detail.group.name),
          )
        : null;
    return [
      const SizedBox(height: TocoSpace.sm),
      _presentation(detail, total),
      if (role.canManage ||
          (widget.repository.dependents != null &&
              widget.repository.inclusion != null)) ...[
        const TocoSectionTitle('Acciones del grupo'),
        _actions(detail),
      ],
      WorkspaceNotice(message: failure, busy: busy),
      TocoSectionTitle('Integrantes', count: total),
      if (directory.hasError)
        WorkspaceNotice(
          message: 'No se pudo completar la lista de integrantes.',
          onRetry: _reload,
        )
      else if (!directory.hasData)
        const WorkspaceNotice(busy: true),
      GroupRoster(
        members: members.values,
        linked: linked.values,
        memberAction: (member) => _memberAction(member, role),
      ),
      const TocoSectionTitle('Intercambios'),
      if (exchanges.isEmpty && historyControl == null)
        WorkspaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TocoItemHeading(
                leading: TocoIconBadge(icon: Icons.card_giftcard_outlined),
                title: 'Aún no hay intercambios',
                subtitle: Text('Los intercambios del grupo aparecerán aquí.'),
              ),
              if (create != null) ...[
                const SizedBox(height: TocoSpace.lg),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: create,
                ),
              ],
            ],
          ),
        )
      else ...[
        if (create != null) ...[
          Align(alignment: AlignmentDirectional.centerStart, child: create),
          const SizedBox(height: TocoSpace.sm),
        ],
        for (final exchange in exchanges)
          ExchangeCard(
            exchange: exchange,
            onOpen: busy ? null : () => _openExchange(exchange),
          ),
      ],
      ?historyControl,
      if (role != GroupRole.owner)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: busy ? null : _leave,
            child: const Text('Abandonar grupo'),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<(GroupDetails, List<GiftExchange>)>(
        future: _details,
        builder: (context, snapshot) => WorkspacePage(
          title: 'Detalle del grupo',
          wrapTitle: true,
          maxWidth: 820,
          actions: [
            IconButton(
              onPressed: busy ? null : _reload,
              tooltip: 'Actualizar integrantes y grupo',
              icon: const Icon(Icons.refresh),
            ),
          ],
          children: [
            if (snapshot.connectionState != ConnectionState.done &&
                !snapshot.hasData)
              const WorkspaceNotice(busy: true)
            else if (snapshot.hasError)
              WorkspaceNotice(
                message: workspaceMessage(snapshot.error!),
                onRetry: _reload,
              )
            else
              FutureBuilder<AsyncSnapshot<List<LinkedParticipant>>>(
                future: _directory,
                builder: (_, directory) {
                  Widget contents(
                    List<GiftExchange> exchanges, [
                    Widget? control,
                  ]) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _body(
                      snapshot.data!.$1,
                      exchanges,
                      directory.data ?? const AsyncSnapshot.waiting(),
                      historyControl: control,
                    ),
                  );
                  if (_history == null) return contents(snapshot.data!.$2);
                  return StreamBuilder<ExchangePage<GiftExchange>>(
                    stream: _history,
                    builder: (_, history) => contents(
                      history.data?.items ?? const [],
                      history.hasError
                          ? WorkspaceNotice(
                              message: workspaceMessage(history.error!),
                              onRetry: () => setState(() => _history = _page()),
                            )
                          : history.connectionState == ConnectionState.waiting
                          ? const WorkspaceNotice(busy: true)
                          : history.data?.hasMore == true
                          ? OutlinedButton(
                              onPressed: () => setState(() {
                                _historySize += exchangePageSize;
                                _history = _page();
                              }),
                              child: const Text('Cargar más intercambios'),
                            )
                          : null,
                    ),
                  );
                },
              ),
          ],
        ),
      );
}
