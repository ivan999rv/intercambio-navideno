import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/profile_avatar_badge.dart';
import '../models/exchange_budget.dart';
import '../models/draw_result.dart';
import '../models/exchange_participation.dart';
import '../models/gift_exchange.dart';
import '../widgets/exchange_draw_section.dart';
import '../widgets/exchange_card.dart';
import '../widgets/shared_gift_preferences.dart';
import '../widgets/secret_paper_access.dart';
import 'administrative_draw_page.dart';
import 'exchange_form_page.dart';
import 'exchange_participants_page.dart';
import 'gift_preferences_page.dart';
import 'personal_draw_page.dart';
import 'exchange_restrictions_page.dart';

class ExchangeDetailsPage extends StatefulWidget {
  const ExchangeDetailsPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    required this.uid,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId;
  final String exchangeId;
  final String uid;

  @override
  State<ExchangeDetailsPage> createState() => _ExchangeDetailsPageState();
}

class _ExchangeDetailsPageState extends State<ExchangeDetailsPage>
    with WorkspaceAction<ExchangeDetailsPage> {
  late Future<(GiftExchange, GroupDetails, ExchangeRoster)> _data = _load();
  Future<List<DrawGiver>>? _myGifts;
  late final _access = widget.repository.watchGroupAccess(
    widget.groupId,
    widget.uid,
  );
  bool _confirming = false;
  GiftExchange? _liveExchange;
  Object? _liveError;
  StreamSubscription<GiftExchange>? _exchangeUpdates;
  StreamSubscription<void>? _rosterUpdates;

  @override
  void initState() {
    super.initState();
    if (widget.repository case final LiveWorkspaceRepository live) {
      _exchangeUpdates = live
          .watchExchange(widget.groupId, widget.exchangeId)
          .listen(
            (exchange) {
              if (!mounted) return;
              setState(() {
                if (_liveExchange?.status != exchange.status) _myGifts = null;
                _liveError = null;
                _liveExchange = exchange;
              });
            },
            onError: (Object error) {
              if (mounted) setState(() => _liveError = error);
            },
          );
      _rosterUpdates = live
          .watchRosterChanges(widget.groupId, widget.exchangeId)
          .listen((_) {
            if (mounted) _reload();
          }, onError: (Object _) {});
    }
  }

  @override
  void dispose() {
    unawaited(_exchangeUpdates?.cancel());
    unawaited(_rosterUpdates?.cancel());
    super.dispose();
  }

  void _openRestrictions() => _open(
    ExchangeRestrictionsPage(
      repository: widget.repository,
      groupId: widget.groupId,
      exchangeId: widget.exchangeId,
      uid: widget.uid,
    ),
  );

  void _openParticipants() => _open(
    ExchangeParticipantsPage(
      repository: widget.repository.participation,
      groupId: widget.groupId,
      exchangeId: widget.exchangeId,
      uid: widget.uid,
    ),
    message: 'Selección guardada.',
  );

  void _openSharedPreferences(ExchangeParticipant person) {
    final repository = widget.repository.drawResults!;
    final rights = widget.repository.watchGroupAccess(
      widget.groupId,
      widget.uid,
    );
    final data = repository.participantPreferences(
      widget.groupId,
      widget.exchangeId,
      person.id,
    );
    showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: Text('Gustos de ${person.displayName}'),
        scrollable: true,
        content: StreamBuilder<GroupAccess?>(
          stream: rights,
          builder: (context, access) {
            if (access.connectionState == ConnectionState.waiting) {
              return const WorkspaceNotice(busy: true);
            }
            if (access.data?.role.canManage != true) {
              return const Text(
                'Tu cuenta no puede consultar estas preferencias.',
              );
            }
            return FutureBuilder<SharedGiftDetails>(
              future: data,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(workspaceMessage(snapshot.error!));
                }
                if (snapshot.data case final details?) {
                  return SharedGiftPreferences(details);
                }
                return const WorkspaceNotice(busy: true);
              },
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<(GiftExchange, GroupDetails, ExchangeRoster)> _load() {
    final request = _readExchange();
    // An exchange or a route can disappear before the next frame subscribes.
    request.ignore();
    return request;
  }

  Future<(GiftExchange, GroupDetails, ExchangeRoster)> _readExchange() async {
    final exchange = await widget.repository.getExchange(
      widget.groupId,
      widget.exchangeId,
    );
    final group = await widget.repository.groupDetails(
      widget.groupId,
      widget.uid,
    );
    final roster = exchange.status == ExchangeStatus.deleting
        ? const ExchangeRoster([], {})
        : await widget.repository.participation.loadRoster(
            widget.groupId,
            widget.exchangeId,
          );
    return (exchange, group, roster);
  }

  Future<void> _delete(
    GiftExchange exchange,
    LiveWorkspaceRepository service,
  ) async {
    if (_confirming || busy) return;
    _confirming = true;
    try {
      final removed = await showDialog<bool>(
        context: context,
        builder: (_) => _DeleteExchangeDialog(
          exchange: exchange,
          delete: () =>
              service.deleteExchange(widget.groupId, widget.exchangeId),
        ),
      );
      if (removed == true && mounted) {
        await Navigator.of(context).maybePop();
      }
    } finally {
      _confirming = false;
    }
  }

  Widget _deletionSection(
    GiftExchange exchange,
    LiveWorkspaceRepository service,
  ) {
    final pending = exchange.status == ExchangeStatus.deleting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TocoSectionTitle('Eliminación del intercambio'),
        WorkspaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                pending
                    ? 'La eliminación está pendiente. Puedes reanudarla desde aquí.'
                    : 'La eliminación es definitiva y afecta a todos los participantes.',
              ),
              const SizedBox(height: TocoSpace.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: TocoPalette.error,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: busy ? null : () => _delete(exchange, service),
                  icon: Icon(pending ? Icons.refresh : Icons.delete_outline),
                  label: Text(
                    pending ? 'Reanudar eliminación' : 'Eliminar intercambio',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _reload() {
    final next = _load();
    setState(() {
      _data = next;
      _liveError = null;
      _myGifts = null;
    });
  }

  Future<void> _open(Widget page, {String? message}) async {
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    _reload();
    if (changed == true && message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _cancel(GiftExchange exchange) async {
    if (busy || _confirming) return;
    _confirming = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: const Text('¿Cancelar el intercambio?'),
          content: Text(
            '«${exchange.name}» quedará cancelado y ya no admitirá cambios.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Confirmar cancelación'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await act(() async {
        await widget.repository.cancelExchange(
          widget.groupId,
          widget.exchangeId,
        );
        if (mounted) _reload();
      });
    } finally {
      _confirming = false;
    }
  }

  List<Widget> _content(
    GiftExchange exchange,
    GroupDetails group,
    ExchangeRoster roster,
    GroupAccess? access,
  ) {
    final canManage = access?.role.canManage == true;
    final canEdit = exchange.status.isEditable && canManage;
    final drawResults = widget.repository.drawResults;
    final drawn = exchange.status.isDrawn;
    final live = switch (widget.repository) {
      final LiveWorkspaceRepository repository when canManage => repository,
      _ => null,
    };
    if (exchange.status == ExchangeStatus.deleting) {
      return [
        WorkspaceHeading(exchange.name),
        if (live != null)
          _deletionSection(exchange, live)
        else
          const WorkspaceNotice(
            message: 'El intercambio ya no está disponible.',
          ),
      ];
    }

    final registered = roster.registered.toList();
    final ownProfiles = registered
        .where((person) => person.ownerUid == widget.uid)
        .toList();
    final compactHeader =
        MediaQuery.sizeOf(context).width < 400 &&
        MediaQuery.textScalerOf(context).scale(16) >= 28;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(exchange.name, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: TocoSpace.xs),
        Text(group.group.name),
        const SizedBox(height: TocoSpace.sm),
        ExchangeStatusBadge(exchange.status),
      ],
    );
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flex(
          direction: compactHeader ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const TocoIconBadge(
              icon: Icons.card_giftcard_outlined,
              color: TocoPalette.cherryDeep,
              background: TocoPalette.cherrySoft,
            ),
            if (compactHeader) ...[
              const SizedBox(height: TocoSpace.sm),
              heading,
            ] else ...[
              const SizedBox(width: TocoSpace.md),
              Expanded(child: heading),
            ],
          ],
        ),
        const SizedBox(height: TocoSpace.md),
        const Divider(height: 1),
        const SizedBox(height: TocoSpace.sm),
        ExchangeFact(
          Icons.calendar_month_outlined,
          'Entrega: ${MaterialLocalizations.of(context).formatFullDate(exchange.date)}',
        ),
        ExchangeFact(
          Icons.payments_outlined,
          ExchangeBudget.label(exchange.budgetCents),
        ),
        if (exchange.description.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(exchange.description),
        ],
      ],
    );
    return [
      if (drawn && drawResults != null)
        FutureBuilder<List<DrawGiver>>(
          future: _myGifts ??= drawResults.myGifts(
            widget.groupId,
            widget.exchangeId,
          ),
          builder: (context, snapshot) {
            final gifts = snapshot.data;
            return WorkspaceCard(
              child: ExchangePaperLayout(
                summary: summary,
                papers: gifts == null || gifts.isEmpty
                    ? null
                    : SecretPaperAccess(
                        givers: gifts,
                        onOpen: busy
                            ? null
                            : (giver) => _open(
                                PersonalDrawPage(
                                  repository: drawResults,
                                  groupId: widget.groupId,
                                  exchangeId: widget.exchangeId,
                                  exchangeName: exchange.name,
                                  giver: giver,
                                ),
                              ),
                      ),
              ),
            );
          },
        )
      else
        WorkspaceCard(child: summary),
      WorkspaceNotice(message: failure, busy: busy),
      if (canManage) ...[
        const TocoSectionTitle('Administrar intercambio'),
        TocoActionGrid(
          children: [
            if (canEdit)
              TocoActionButton(
                icon: Icons.group_add_outlined,
                label: 'Seleccionar participantes',
                primary: true,
                onPressed: busy ? null : _openParticipants,
              ),
            if (canEdit)
              TocoActionButton(
                icon: Icons.edit_outlined,
                label: 'Editar intercambio',
                onPressed: busy
                    ? null
                    : () => _open(
                        ExchangeFormPage(
                          repository: widget.repository,
                          groupId: widget.groupId,
                          creatorUid: widget.uid,
                          groupName: group.group.name,
                          existing: exchange,
                        ),
                        message: 'Intercambio actualizado.',
                      ),
              ),
            TocoActionButton(
              icon: Icons.alt_route_outlined,
              label: 'Restricciones',
              onPressed: busy ? null : _openRestrictions,
            ),
            if (drawn && drawResults != null && access?.canRevealDraw == true)
              TocoActionButton(
                icon: Icons.visibility_outlined,
                label: '¿Quién le dará a quién?',
                onPressed: busy
                    ? null
                    : () => _open(
                        AdministrativeDrawPage(
                          repository: drawResults,
                          access: widget.repository.watchGroupAccess(
                            widget.groupId,
                            widget.uid,
                          ),
                          groupId: widget.groupId,
                          exchangeId: widget.exchangeId,
                        ),
                      ),
              ),
          ],
        ),
        if (canEdit)
          TocoNavigationRow(
            icon: Icons.cancel_outlined,
            label: 'Cancelar intercambio',
            onTap: busy ? null : () => _cancel(exchange),
          ),
      ],
      TocoSectionTitle('Participantes registrados (${registered.length})'),
      if (registered.isEmpty)
        const TocoEmptyState(
          icon: Icons.group_outlined,
          title: 'Aún no hay participantes registrados.',
          message: 'Los participantes seleccionados aparecerán aquí.',
        ),
      if (registered.isNotEmpty)
        WorkspaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, person) in registered.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  key: ValueKey(person.id),
                  padding: const EdgeInsets.symmetric(
                    horizontal: TocoSpace.lg,
                    vertical: TocoSpace.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TocoItemHeading(
                        leading: ProfileAvatarBadge(
                          name: person.displayName,
                          size: 40,
                          avatar: person.kind == ExchangeParticipantKind.linked
                              ? ProfileAvatar.gold
                              : ProfileAvatar.cherry,
                        ),
                        title: person.displayName,
                        trailing: canManage && drawResults != null
                            ? IconButton(
                                tooltip:
                                    'Ver gustos compartidos de ${person.displayName}',
                                onPressed: busy
                                    ? null
                                    : () => _openSharedPreferences(person),
                                icon: const Icon(
                                  Icons.favorite_border,
                                  color: TocoPalette.cherry,
                                ),
                              )
                            : null,
                        subtitle: person.guardianName == null
                            ? null
                            : Text('A cargo de ${person.guardianName}'),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      if (ownProfiles.isNotEmpty) ...[
        const TocoSectionTitle('Tus preferencias en este intercambio'),
        WorkspaceCard(
          child: Column(
            children: [
              for (final person in ownProfiles)
                TocoNavigationRow(
                  icon: Icons.edit_outlined,
                  label: ownProfiles.length == 1
                      ? 'Gustos y preferencias'
                      : 'Editar gustos de ${person.displayName}',
                  onTap: busy
                      ? null
                      : () => _open(
                          GiftPreferencesPage(
                            repository: widget.repository.participation,
                            groupId: widget.groupId,
                            exchangeId: widget.exchangeId,
                            person: person,
                            editable:
                                exchange.status != ExchangeStatus.canceled,
                            personalProfiles:
                                widget.repository.personalProfiles,
                          ),
                          message: 'Preferencias guardadas.',
                        ),
                ),
            ],
          ),
        ),
      ],
      if (canEdit)
        ExchangeDrawSection(
          repository: widget.repository,
          groupId: widget.groupId,
          exchange: exchange,
          roster: roster,
          uid: widget.uid,
          onFinalized: _reload,
          onRestrictions: _openRestrictions,
          onParticipants: _openParticipants,
        ),
      if (live != null) _deletionSection(exchange, live),
    ];
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<GroupAccess?>(
    stream: _access,
    builder: (_, rights) =>
        FutureBuilder<(GiftExchange, GroupDetails, ExchangeRoster)>(
          future: _data,
          builder: (context, snapshot) => WorkspacePage(
            title: 'Detalle del intercambio',
            wrapTitle: true,
            actions: [
              IconButton(
                onPressed: busy ? null : _reload,
                tooltip: 'Actualizar intercambio',
                icon: const Icon(Icons.refresh),
              ),
            ],
            children: [
              if (_liveError case final error?)
                WorkspaceNotice(
                  message: workspaceMessage(error),
                  onRetry: _reload,
                )
              else if (snapshot.connectionState != ConnectionState.done &&
                  !snapshot.hasData)
                const WorkspaceNotice(busy: true)
              else if (snapshot.data case final data?)
                ..._content(
                  _liveExchange ?? data.$1,
                  data.$2,
                  data.$3,
                  rights.data,
                )
              else
                WorkspaceNotice(
                  message: workspaceMessage(snapshot.error!),
                  onRetry: _reload,
                ),
            ],
          ),
        ),
  );
}

class _DeleteExchangeDialog extends StatefulWidget {
  const _DeleteExchangeDialog({required this.exchange, required this.delete});
  final GiftExchange exchange;
  final Future<void> Function() delete;

  @override
  State<_DeleteExchangeDialog> createState() => _DeleteExchangeDialogState();
}

class _DeleteExchangeDialogState extends State<_DeleteExchangeDialog>
    with WorkspaceAction<_DeleteExchangeDialog> {
  bool _acknowledged = false;

  @override
  Widget build(BuildContext context) {
    final drawn = widget.exchange.status.isDrawn;
    final pending = widget.exchange.status == ExchangeStatus.deleting;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(
          pending ? '¿Reanudar la eliminación?' : '¿Eliminar intercambio?',
        ),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              pending
                  ? 'Tocó continuará la limpieza de «${widget.exchange.name}».'
                  : '«${widget.exchange.name}» se eliminará definitivamente para todos los participantes.',
            ),
            if (drawn) ...[
              const SizedBox(height: TocoSpace.sm),
              const Text(
                'Se perderán todas sus asignaciones y nadie podrá volver a abrir sus papelitos.',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Entiendo que se perderán las asignaciones'),
                value: _acknowledged,
                onChanged: busy
                    ? null
                    : (value) => setState(() => _acknowledged = value ?? false),
              ),
            ],
            WorkspaceNotice(message: failure, busy: busy),
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: busy || (drawn && !_acknowledged)
                ? null
                : () => act(() async {
                    await widget.delete();
                    if (!mounted) return;
                    Navigator.of(this.context).pop(true);
                  }),
            child: Text(
              pending
                  ? 'Continuar eliminación'
                  : failure == null
                  ? 'Eliminar definitivamente'
                  : 'Reintentar eliminación',
            ),
          ),
        ],
      ),
    );
  }
}
