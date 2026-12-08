import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import '../../shared/widgets/toco_feedback.dart';
import '../../shared/widgets/toco_layout.dart';
import '../../shared/widgets/workspace_widgets.dart';
import '../profiles/profile_avatar_badge.dart';
import 'inclusion_repository.dart';

String inclusionDate(BuildContext context, DateTime date) {
  final locale = MaterialLocalizations.of(context);
  final time = date.toLocal();
  return '${locale.formatMediumDate(time)} · ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
}

class InclusionStatusBadge extends StatelessWidget {
  const InclusionStatusBadge(this.status, {super.key});

  final InclusionStatus status;

  @override
  Widget build(BuildContext context) {
    final (foreground, background) = switch (status) {
      InclusionStatus.accepted => (
        TocoPalette.success,
        TocoPalette.successSoft,
      ),
      InclusionStatus.rejected => (
        TocoPalette.cherryDeep,
        TocoPalette.cherrySoft,
      ),
      InclusionStatus.canceled => (TocoPalette.muted, TocoPalette.ivory),
      InclusionStatus.pending => (TocoPalette.goldInk, TocoPalette.goldSoft),
    };
    return TocoStatusBadge(
      status.label,
      color: foreground,
      background: background,
    );
  }
}

class InclusionRequestCard extends StatelessWidget {
  const InclusionRequestCard(
    this.request, {
    this.actions = const [],
    this.onOpenGroup,
    super.key,
  });

  final InclusionRequest request;
  final List<Widget> actions;
  final VoidCallback? onOpenGroup;

  @override
  Widget build(BuildContext context) => WorkspaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TocoItemHeading(
          leading: ProfileAvatarBadge(name: request.dependentName, size: 46),
          title: request.dependentName,
          subtitle: Align(
            alignment: AlignmentDirectional.centerStart,
            child: InclusionStatusBadge(request.status),
          ),
        ),
        const SizedBox(height: TocoSpace.md),
        TocoMetaLine(Icons.person_outline, 'Solicita ${request.requesterName}'),
        TocoMetaLine(Icons.groups_outlined, request.groupName),
        TocoMetaLine(
          Icons.event_outlined,
          'Enviada el ${inclusionDate(context, request.requestedAt)}',
        ),
        if (request.reminderCount > 0)
          TocoMetaLine(
            Icons.notifications_none,
            'Recordatorios enviados: ${request.reminderCount}',
          ),
        if (request.resolvedAt case final date?)
          TocoMetaLine(
            Icons.check_circle_outline,
            'Resuelta el ${inclusionDate(context, date)}',
          ),
        if (request.reason case final reason?)
          TocoMetaLine(Icons.chat_bubble_outline, reason),
        if (onOpenGroup case final open?) ...[
          const SizedBox(height: TocoSpace.sm),
          const Divider(height: 1),
          TocoNavigationRow(
            icon: Icons.groups_outlined,
            label: 'Ir al grupo',
            onTap: open,
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: TocoSpace.md),
          const Divider(height: 1),
          const SizedBox(height: TocoSpace.md),
          TocoActionGrid(children: actions),
        ],
      ],
    ),
  );
}

class GroupRequestsPage extends StatefulWidget {
  const GroupRequestsPage({
    required this.repository,
    required this.groupId,
    required this.uid,
    this.requestId,
    this.onOpenGroup,
    super.key,
  });

  final InclusionRepository repository;
  final String groupId, uid;
  final String? requestId;
  final VoidCallback? onOpenGroup;

  @override
  State<GroupRequestsPage> createState() => _GroupRequestsPageState();
}

class _GroupRequestsPageState extends State<GroupRequestsPage>
    with WorkspaceAction<GroupRequestsPage> {
  late final _manager = widget.repository.watchManager(
    widget.groupId,
    widget.uid,
  );
  late final _requests = widget.requestId == null
      ? widget.repository.watchPending(widget.groupId)
      : widget.repository
            .watchRequest(widget.groupId, widget.requestId!)
            .map((request) => [?request]);

  Future<void> _resolve(InclusionRequest request, bool approve) async {
    final reason = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _ResolutionDialog(request.dependentName, approve),
    );
    if (reason == null || !mounted) return;
    await act(() async {
      final status = await widget.repository.act(
        widget.groupId,
        request.id,
        approve ? InclusionAction.approve : InclusionAction.reject,
        reason: !approve && reason.isNotEmpty ? reason : null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(status.label)));
      }
    });
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: _manager,
    builder: (context, role) => WorkspacePage(
      title: widget.requestId == null
          ? 'Solicitudes pendientes'
          : 'Detalle de solicitud',
      wrapTitle: true,
      maxWidth: 650,
      children: [
        WorkspaceNotice(message: failure, busy: busy),
        if (widget.requestId == null && widget.onOpenGroup != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: widget.onOpenGroup,
              icon: const Icon(Icons.groups_outlined),
              label: const Text('Ir al grupo'),
            ),
          ),
        if (role.hasError || (role.data == false && widget.requestId == null))
          const WorkspaceNotice(
            message: 'Tu cuenta no puede consultar las solicitudes del grupo.',
          )
        else if (!role.hasData)
          const WorkspaceNotice(busy: true)
        else
          StreamBuilder<List<InclusionRequest>>(
            stream: _requests,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return WorkspaceNotice(
                  message: workspaceMessage(snapshot.error!),
                );
              }
              final requests = snapshot.data;
              if (requests == null) return const WorkspaceNotice(busy: true);
              if (requests.isEmpty) {
                return TocoEmptyState(
                  icon: Icons.inbox_outlined,
                  title: widget.requestId == null
                      ? 'Estás al día'
                      : 'Solicitud no disponible',
                  message: widget.requestId == null
                      ? 'El grupo no tiene incorporaciones pendientes.'
                      : 'Comprueba que sigues teniendo acceso al grupo.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.requestId == null)
                    TocoSectionTitle('Por resolver', count: requests.length),
                  for (final request in requests)
                    InclusionRequestCard(
                      request,
                      onOpenGroup: widget.requestId == null
                          ? null
                          : widget.onOpenGroup,
                      actions: [
                        if (role.data == true &&
                            request.status == InclusionStatus.pending) ...[
                          TocoActionButton(
                            icon: Icons.check,
                            label: 'Autorizar',
                            primary: true,
                            onPressed: busy
                                ? null
                                : () => _resolve(request, true),
                          ),
                          TocoActionButton(
                            icon: Icons.close,
                            label: 'Rechazar',
                            onPressed: busy
                                ? null
                                : () => _resolve(request, false),
                          ),
                        ],
                      ],
                    ),
                ],
              );
            },
          ),
      ],
    ),
  );
}

class _ResolutionDialog extends StatefulWidget {
  const _ResolutionDialog(this.name, this.approve);
  final String name;
  final bool approve;

  @override
  State<_ResolutionDialog> createState() => _ResolutionDialogState();
}

class _ResolutionDialogState extends State<_ResolutionDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      widget.approve ? '¿Autorizar incorporación?' : '¿Rechazar solicitud?',
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.approve
              ? '${widget.name} quedará vinculada al grupo.'
              : 'Se informará al responsable de ${widget.name}.',
        ),
        if (!widget.approve) ...[
          const SizedBox(height: TocoSpace.sm),
          const Text('Motivo (opcional)'),
          TextField(
            controller: _reason,
            maxLength: 300,
            minLines: 2,
            maxLines: 4,
            decoration: workspaceField('Motivo').copyWith(labelText: null),
          ),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Volver'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_reason.text.trim()),
        child: Text(
          widget.approve ? 'Confirmar autorización' : 'Confirmar rechazo',
        ),
      ),
    ],
  );
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    required this.repository,
    required this.uid,
    this.inbox,
    required this.onRequest,
    required this.onPending,
    required this.onGroup,
    super.key,
  });

  final InclusionRepository repository;
  final String uid;
  final Stream<NotificationInbox>? inbox;
  final ValueChanged<TocoNotification> onRequest;
  final ValueChanged<String> onPending, onGroup;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class NotificationBell extends StatefulWidget {
  const NotificationBell({
    required this.repository,
    required this.uid,
    this.inbox,
    required this.onPressed,
    super.key,
  });
  final InclusionRepository repository;
  final String uid;
  final Stream<NotificationInbox>? inbox;
  final VoidCallback onPressed;

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  late final _inbox = widget.inbox ?? widget.repository.watchInbox(widget.uid);

  @override
  Widget build(BuildContext context) => StreamBuilder<NotificationInbox>(
    stream: _inbox,
    builder: (context, snapshot) {
      final count = snapshot.data?.unreadIds.length ?? 0;
      return IconButton(
        tooltip: count == 0
            ? 'Notificaciones'
            : 'Notificaciones sin leer: $count',
        onPressed: widget.onPressed,
        style: IconButton.styleFrom(
          backgroundColor: TocoPalette.ivory,
          foregroundColor: TocoPalette.cherryDeep,
          minimumSize: const Size(48, 48),
        ),
        icon: Badge(
          backgroundColor: TocoPalette.cherry,
          textColor: TocoPalette.white,
          isLabelVisible: count > 0,
          label: ExcludeSemantics(
            child: Text(
              count > 99 ? '99+' : '$count',
              textScaler: TextScaler.noScaling,
            ),
          ),
          child: const Icon(Icons.notifications_none),
        ),
      );
    },
  );
}

class _NotificationsPageState extends State<NotificationsPage>
    with WorkspaceAction<NotificationsPage> {
  late Stream<NotificationInbox> _inbox =
      widget.inbox ?? widget.repository.watchInbox(widget.uid);
  int _retry = 0;

  IconData _icon(NotificationType type) => switch (type) {
    NotificationType.requested => Icons.person_add_outlined,
    NotificationType.reminded => Icons.schedule_outlined,
    NotificationType.accepted => Icons.check_circle_outline,
    NotificationType.rejected => Icons.do_not_disturb_alt_outlined,
    NotificationType.canceled => Icons.cancel_outlined,
    NotificationType.drawAvailable => Icons.card_giftcard_outlined,
    NotificationType.creationRequested => Icons.admin_panel_settings_outlined,
    NotificationType.creationApproved ||
    NotificationType.creationGranted => Icons.check_circle_outline,
    NotificationType.creationRejected ||
    NotificationType.creationRevoked => Icons.do_not_disturb_alt_outlined,
    NotificationType.exchangeCreated => Icons.add_box_outlined,
    NotificationType.exchangeEdited ||
    NotificationType.exchangeRescheduled => Icons.edit_calendar_outlined,
    NotificationType.exchangeCanceled => Icons.event_busy_outlined,
    NotificationType.accountInvitation ||
    NotificationType.groupAdminAdded ||
    NotificationType.groupAdminRemoved => Icons.group_outlined,
    NotificationType.reminderWeek ||
    NotificationType.reminderThree ||
    NotificationType.reminderTomorrow ||
    NotificationType.reminderToday ||
    NotificationType.reminderThanks => Icons.notifications_active_outlined,
    NotificationType.paperUpdated => Icons.mark_email_unread_outlined,
  };

  Future<void> _mark(Iterable<String> ids) =>
      act(() => widget.repository.markRead(widget.uid, ids));

  @override
  Widget build(BuildContext context) => StreamBuilder<NotificationInbox>(
    key: ValueKey(_retry),
    stream: _inbox,
    builder: (context, snapshot) {
      final inbox = snapshot.data;
      return WorkspacePage(
        title: 'Notificaciones',
        wrapTitle: true,
        maxWidth: 700,
        children: [
          WorkspaceNotice(message: failure, busy: busy),
          if (snapshot.hasError)
            WorkspaceNotice(
              message: workspaceMessage(snapshot.error!),
              onRetry: () => setState(() {
                _inbox =
                    widget.inbox ?? widget.repository.watchInbox(widget.uid);
                _retry++;
              }),
            )
          else if (inbox == null)
            const WorkspaceNotice(busy: true)
          else ...[
            TocoSectionTitle('Sin leer (${inbox.unreadIds.length})'),
            if (inbox.unreadIds.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: busy ? null : () => _mark(inbox.unreadIds),
                  child: const Text('Marcar todas como leídas'),
                ),
              ),
            if (inbox.pendingGroups.isNotEmpty) ...[
              TocoSectionTitle(
                'Solicitudes pendientes (${inbox.pendingCount})',
              ),
              if (inbox.pendingCount > 0)
                WorkspaceCard(
                  padding: const EdgeInsets.symmetric(
                    vertical: TocoSpace.xs,
                    horizontal: TocoSpace.sm,
                  ),
                  child: Column(
                    children: [
                      for (final group in inbox.pendingGroups.entries.where(
                        (entry) => entry.value > 0,
                      ))
                        TocoNavigationRow(
                          icon: Icons.group_add_outlined,
                          label:
                              '${inbox.events.where((item) => item.groupId == group.key).firstOrNull?.groupName ?? 'Grupo'} (${group.value})',
                          onTap: () => widget.onPending(group.key),
                        ),
                    ],
                  ),
                ),
            ],
            if (inbox.events.isNotEmpty) const TocoSectionTitle('Recientes'),
            if (inbox.events.isEmpty)
              const TocoEmptyState(
                icon: Icons.notifications_none,
                title: 'Sin notificaciones',
                message: 'Aquí aparecerán las novedades de tus grupos.',
              ),
            for (final event in inbox.events)
              _tile(event, inbox.readIds.contains(event.id)),
          ],
        ],
      );
    },
  );

  Widget _tile(TocoNotification event, bool read) => WorkspaceCard(
    tint: read ? TocoPalette.white : TocoPalette.goldSoft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TocoItemHeading(
          leading: TocoIconBadge(
            icon: _icon(event.type),
            color: read ? TocoPalette.muted : TocoPalette.cherry,
            background: read ? TocoPalette.ivory : TocoPalette.white,
          ),
          title: event.type.title,
          subtitle: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TocoStatusBadge(
              read ? 'Leída' : 'Sin leer',
              color: read ? TocoPalette.muted : TocoPalette.cherryDeep,
              background: read ? TocoPalette.ivory : TocoPalette.cherrySoft,
            ),
          ),
          trailing: read
              ? null
              : IconButton(
                  onPressed: busy ? null : () => _mark([event.id]),
                  tooltip: 'Marcar como leída',
                  icon: const Icon(Icons.done_outlined),
                ),
        ),
        const SizedBox(height: TocoSpace.md),
        if ((event.exchangeName ?? event.dependentName) case final title?)
          Text(title, style: Theme.of(context).textTheme.titleSmall),
        if (event.type.body case final body?) Text(body),
        if (!event.type.platformNotice && event.groupName.isNotEmpty)
          TocoMetaLine(Icons.groups_outlined, event.groupName),
        if (event.administrative && event.requesterName != null)
          TocoMetaLine(Icons.person_outline, event.requesterName!),
        if (event.reason case final reason?)
          TocoMetaLine(Icons.chat_bubble_outline, reason),
        TocoMetaLine(
          Icons.schedule_outlined,
          inclusionDate(context, event.createdAt),
        ),
        const SizedBox(height: TocoSpace.sm),
        const Divider(height: 1),
        const SizedBox(height: TocoSpace.sm),
        TocoActionGrid(
          children: [
            TocoActionButton(
              icon: Icons.open_in_new,
              label: switch (event.type) {
                NotificationType.paperUpdated => 'Ver papelito',
                NotificationType.accountInvitation => 'Ver invitación',
                NotificationType.creationRequested =>
                  'Abrir Superadministración',
                _ when event.type.platformNotice => 'Ver autorización',
                _ when event.exchangeId != null => 'Ver intercambio',
                _ when event.requestId != null => 'Ver solicitud',
                _ => 'Ir al grupo',
              },
              onPressed: busy
                  ? null
                  : () async {
                      if (!read) await _mark([event.id]);
                      if (mounted) widget.onRequest(event);
                    },
            ),
            if (!event.type.platformNotice &&
                event.type != NotificationType.accountInvitation &&
                (event.exchangeId != null || event.requestId != null))
              TocoActionButton(
                icon: Icons.groups_outlined,
                label: 'Ir al grupo',
                onPressed: () => widget.onGroup(event.groupId),
              ),
          ],
        ),
      ],
    ),
  );
}
