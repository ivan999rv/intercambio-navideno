import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../../inclusion/inclusion_pages.dart';
import '../../inclusion/inclusion_repository.dart';
import '../models/dependent_profile.dart';
import '../repositories/dependents_repository.dart';

class DependentGroupsPage extends StatefulWidget {
  const DependentGroupsPage({
    required this.repository,
    required this.uid,
    required this.profile,
    required this.loadGroups,
    this.inclusion,
    this.initialGroupId,
    this.showHistory = false,
    super.key,
  });

  final DependentsRepository repository;
  final String uid;
  final DependentProfile profile;
  final Future<List<FamilyGroup>> Function() loadGroups;
  final InclusionRepository? inclusion;
  final String? initialGroupId;
  final bool showHistory;

  @override
  State<DependentGroupsPage> createState() => _DependentGroupsPageState();
}

class _DependentGroupsPageState extends State<DependentGroupsPage>
    with WorkspaceAction<DependentGroupsPage> {
  late Future<(List<FamilyGroup>, Set<String>)> _data = _load();
  bool _confirming = false;

  Future<(List<FamilyGroup>, Set<String>)> _load() => (
    widget.loadGroups(),
    widget.repository.linkedGroups(widget.uid, widget.profile.id),
  ).wait;

  void _reload() {
    final next = _load();
    setState(() {
      _data = next;
    });
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _link(FamilyGroup group) => act(() async {
    await widget.repository.linkDependent(
      widget.uid,
      widget.profile.id,
      group.id,
    );
    if (!mounted) return;
    _reload();
    _notice('Perfil vinculado a ${group.name}.');
  });

  Future<void> _request(
    FamilyGroup group,
    String subject,
    InclusionAction action,
  ) async {
    if (busy || _confirming) return;
    if (action == InclusionAction.cancel) {
      _confirming = true;
      final confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: const Text('¿Cancelar la solicitud?'),
          scrollable: true,
          content: const Text(
            'El grupo dejará de verla entre las solicitudes pendientes.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Cancelar solicitud'),
            ),
          ],
        ),
      );
      _confirming = false;
      if (!mounted || confirmed != true) return;
    }
    await act(() async {
      final status = await widget.inclusion!.act(group.id, subject, action);
      if (!mounted) return;
      if (status == InclusionStatus.accepted) _reload();
      _notice(switch (action) {
        InclusionAction.cancel => 'Solicitud cancelada.',
        InclusionAction.remind => 'Recordatorio enviado.',
        _ =>
          status == InclusionStatus.accepted
              ? 'Incorporación autorizada.'
              : 'Solicitud enviada correctamente.',
      });
    });
  }

  Future<void> _synchronize() => act(() async {
    await widget.repository.synchronizeDependent(widget.uid, widget.profile.id);
    if (mounted) _notice('Vínculos sincronizados.');
  });

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<(List<FamilyGroup>, Set<String>)>(
        future: _data,
        builder: (context, snapshot) => WorkspacePage(
          title: widget.showHistory
              ? 'Solicitudes de incorporación'
              : 'Grupos vinculados',
          wrapTitle: true,
          maxWidth: 620,
          actions: [
            if (widget.profile.active && snapshot.data?.$2.isNotEmpty == true)
              IconButton(
                onPressed: busy ? null : _synchronize,
                tooltip: 'Sincronizar vínculos',
                icon: const Icon(Icons.sync),
              ),
          ],
          children: [
            TocoSectionTitle(widget.profile.displayName),
            WorkspaceNotice(message: failure, busy: busy),
            if (snapshot.connectionState != ConnectionState.done)
              const WorkspaceNotice(busy: true)
            else if (snapshot.hasError)
              WorkspaceNotice(
                message: workspaceMessage(snapshot.error!),
                onRetry: _reload,
              )
            else ...[
              if (snapshot.data!.$1.isEmpty)
                const TocoEmptyState(
                  icon: Icons.link_off,
                  title: 'Sin grupos disponibles',
                  message: 'Únete a un grupo para vincular este perfil.',
                ),
              for (final group in snapshot.data!.$1.where(
                (group) =>
                    widget.initialGroupId == null ||
                    group.id == widget.initialGroupId,
              ))
                if (widget.inclusion case final inclusion?)
                  _GroupRequestPanel(
                    key: ValueKey(group.id),
                    repository: inclusion,
                    uid: widget.uid,
                    person: widget.profile.id,
                    group: group,
                    linked: snapshot.data!.$2.contains(group.id),
                    busy: busy,
                    active: widget.profile.active,
                    showHistory: widget.showHistory,
                    onAction: (id, action) => _request(group, id, action),
                  )
                else
                  WorkspaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const TocoIconBadge(icon: Icons.groups_outlined),
                            const SizedBox(width: TocoSpace.md),
                            Expanded(
                              child: Text(
                                group.name,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: TocoSpace.sm),
                        if (snapshot.data!.$2.contains(group.id))
                          const TocoStatusBadge(
                            'Vinculado',
                            color: TocoPalette.success,
                            background: TocoPalette.successSoft,
                          )
                        else
                          OutlinedButton(
                            onPressed: busy ? null : () => _link(group),
                            child: const Text('Vincular a este grupo'),
                          ),
                      ],
                    ),
                  ),
            ],
          ],
        ),
      );
}

class _GroupRequestPanel extends StatefulWidget {
  const _GroupRequestPanel({
    required this.repository,
    required this.uid,
    required this.person,
    required this.group,
    required this.linked,
    required this.busy,
    required this.showHistory,
    required this.active,
    required this.onAction,
    super.key,
  });

  final InclusionRepository repository;
  final String uid, person;
  final FamilyGroup group;
  final bool linked, busy, showHistory, active;
  final void Function(String, InclusionAction) onAction;

  @override
  State<_GroupRequestPanel> createState() => _GroupRequestPanelState();
}

class _GroupRequestPanelState extends State<_GroupRequestPanel> {
  late final _items = widget.repository.watchMine(
    widget.group.id,
    widget.uid,
    widget.person,
  );
  late final _manager = widget.repository.watchManager(
    widget.group.id,
    widget.uid,
  );
  Timer? _timer;
  DateTime? _scheduled;
  late final _linkState = widget.repository.watchLinked(
    widget.group.id,
    widget.uid,
    widget.person,
  );

  void _wakeAt(DateTime? date, DateTime now) {
    if (_scheduled == date) return;
    _scheduled = date;
    _timer?.cancel();
    if (date != null && date.isAfter(now)) {
      _timer = Timer(date.difference(now), () {
        if (mounted) setState(() => _scheduled = null);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: _manager,
    builder: (context, role) => StreamBuilder<bool>(
      stream: _linkState,
      initialData: widget.linked,
      builder: (context, link) => StreamBuilder<List<InclusionRequest>>(
        stream: _items,
        builder: (context, snapshot) {
          final items = snapshot.data;
          final latest = items?.firstOrNull;
          final linked = widget.active && link.data == true;
          final showLatest = linked
              ? latest?.status == InclusionStatus.accepted
              : latest?.status != InclusionStatus.accepted;
          final shown = showLatest ? latest : null;
          final pending = shown?.status == InclusionStatus.pending;
          final next = pending ? shown!.nextReminder : shown?.nextRequest;
          final now = DateTime.now();
          final waiting = next?.isAfter(now) ?? false;
          final manager = role.data == true;
          final old = shown == null ? items : items?.skip(1);
          _wakeAt(next, now);
          return WorkspaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TocoItemHeading(
                  leading: const TocoIconBadge(icon: Icons.groups_outlined),
                  title: widget.group.name,
                  subtitle: snapshot.hasData && role.hasData && !link.hasError
                      ? Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: shown != null
                              ? InclusionStatusBadge(shown.status)
                              : TocoStatusBadge(
                                  linked ? 'Vinculado' : 'Sin vinculación',
                                  color: linked
                                      ? TocoPalette.success
                                      : TocoPalette.muted,
                                  background: linked
                                      ? TocoPalette.successSoft
                                      : TocoPalette.ivory,
                                ),
                        )
                      : null,
                ),
                if (snapshot.hasError || role.hasError || link.hasError)
                  const WorkspaceNotice(
                    message:
                        'No se pudieron consultar las solicitudes del grupo.',
                  )
                else if (items == null || !role.hasData)
                  const WorkspaceNotice(busy: true)
                else ...[
                  if (shown != null) ...[
                    const SizedBox(height: TocoSpace.sm),
                    TocoMetaLine(
                      Icons.event_outlined,
                      'Enviada el ${inclusionDate(context, shown.requestedAt)}',
                    ),
                    if (shown.resolvedAt case final date?)
                      TocoMetaLine(
                        Icons.check_circle_outline,
                        'Resuelta el ${inclusionDate(context, date)}',
                      ),
                    if (shown.reason case final reason?)
                      TocoMetaLine(Icons.chat_bubble_outline, reason),
                  ],
                  if (pending && !linked) ...[
                    const SizedBox(height: TocoSpace.sm),
                    Text(
                      manager && widget.active
                          ? 'Puedes vincular este perfil directamente.'
                          : 'El grupo debe autorizar la incorporación.',
                    ),
                    if (waiting && widget.active && !manager)
                      TocoMetaLine(
                        Icons.schedule_outlined,
                        'Próximo recordatorio: ${inclusionDate(context, next!)}',
                      ),
                    const SizedBox(height: TocoSpace.sm),
                    TocoActionGrid(
                      minColumnWidth: 170,
                      children: [
                        if (widget.active)
                          TocoActionButton(
                            icon: manager
                                ? Icons.link
                                : Icons.notifications_none,
                            label: manager
                                ? 'Vincular a este grupo'
                                : 'Reenviar recordatorio',
                            primary: manager,
                            onPressed: widget.busy || (!manager && waiting)
                                ? null
                                : () => widget.onAction(
                                    manager ? widget.person : shown!.id,
                                    manager
                                        ? InclusionAction.submit
                                        : InclusionAction.remind,
                                  ),
                          ),
                        TocoActionButton(
                          icon: Icons.close,
                          label: 'Cancelar solicitud',
                          onPressed: widget.busy
                              ? null
                              : () => widget.onAction(
                                  shown!.id,
                                  InclusionAction.cancel,
                                ),
                        ),
                      ],
                    ),
                  ] else if (!linked && widget.active) ...[
                    if (waiting && !manager)
                      TocoMetaLine(
                        Icons.schedule_outlined,
                        'Puedes volver a solicitar el ${inclusionDate(context, next!)}',
                      ),
                    const SizedBox(height: TocoSpace.md),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TocoActionButton(
                        icon: manager ? Icons.link : Icons.person_add_outlined,
                        label: manager
                            ? 'Vincular a este grupo'
                            : 'Solicitar incorporación',
                        primary: true,
                        onPressed: widget.busy || (waiting && !manager)
                            ? null
                            : () => widget.onAction(
                                widget.person,
                                InclusionAction.submit,
                              ),
                      ),
                    ),
                  ],
                  if (old?.isNotEmpty == true) ...[
                    const SizedBox(height: TocoSpace.md),
                    const Divider(height: 1),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Historial de solicitudes'),
                      initiallyExpanded: widget.showHistory,
                      children: [
                        for (final item in old!)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: TocoSpace.sm,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: InclusionStatusBadge(item.status),
                                ),
                                TocoMetaLine(
                                  Icons.event_outlined,
                                  inclusionDate(
                                    context,
                                    item.resolvedAt ?? item.requestedAt,
                                  ),
                                ),
                                if (item.reason case final reason?)
                                  TocoMetaLine(
                                    Icons.chat_bubble_outline,
                                    reason,
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    ),
  );
}
