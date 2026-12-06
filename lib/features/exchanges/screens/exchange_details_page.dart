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
import 'exchange_form_page.dart';
import 'exchange_participants_page.dart';
import 'gift_preferences_page.dart';
import 'personal_draw_page.dart';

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
  bool _confirming = false;

  Future<(GiftExchange, GroupDetails, ExchangeRoster)> _load() => (
    widget.repository.getExchange(widget.groupId, widget.exchangeId),
    widget.repository.groupDetails(widget.groupId, widget.uid),
    widget.repository.participation.loadRoster(
      widget.groupId,
      widget.exchangeId,
    ),
  ).wait;

  void _reload() {
    final next = _load();
    setState(() {
      _data = next;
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
  ) {
    final canEdit = exchange.status.isEditable && group.role.canManage;
    final drawResults = widget.repository.drawResults;
    final drawn =
        exchange.status == ExchangeStatus.drawn ||
        exchange.status == ExchangeStatus.finished;
    final registered = roster.registered.toList();
    return [
      WorkspaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TocoIconBadge(
                  icon: Icons.card_giftcard_outlined,
                  color: TocoPalette.cherryDeep,
                  background: TocoPalette.cherrySoft,
                ),
                const SizedBox(width: TocoSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exchange.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: TocoSpace.xs),
                      Text(group.group.name),
                      const SizedBox(height: TocoSpace.sm),
                      ExchangeStatusBadge(exchange.status),
                    ],
                  ),
                ),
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
        ),
      ),
      WorkspaceNotice(message: failure, busy: busy),
      if (canEdit) ...[
        const TocoSectionTitle('Administrar intercambio'),
        TocoActionGrid(
          children: [
            TocoActionButton(
              icon: Icons.group_add_outlined,
              label: 'Seleccionar participantes',
              primary: true,
              onPressed: busy
                  ? null
                  : () => _open(
                      ExchangeParticipantsPage(
                        repository: widget.repository.participation,
                        groupId: widget.groupId,
                        exchangeId: widget.exchangeId,
                        uid: widget.uid,
                      ),
                      message: 'Selección guardada.',
                    ),
            ),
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
          ],
        ),
        TocoNavigationRow(
          icon: Icons.cancel_outlined,
          label: 'Cancelar intercambio',
          onTap: busy ? null : () => _cancel(exchange),
        ),
      ],
      if (drawn && drawResults != null)
        FutureBuilder<List<DrawGiver>>(
          future: _myGifts ??= drawResults.myGifts(
            widget.groupId,
            widget.exchangeId,
          ),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const WorkspaceNotice(busy: true);
            }
            if (snapshot.hasError) {
              return WorkspaceNotice(
                message: workspaceMessage(snapshot.error!),
                onRetry: _reload,
              );
            }
            final gifts = snapshot.data!;
            if (gifts.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const TocoSectionTitle('Regalos disponibles'),
                for (final giver in gifts)
                  SecretGiftCard(
                    key: ValueKey('gift-${giver.id}'),
                    name: giver.name,
                    onOpen: busy
                        ? null
                        : () => _open(
                            PersonalDrawPage(
                              repository: drawResults,
                              groupId: widget.groupId,
                              exchangeId: widget.exchangeId,
                              exchangeName: exchange.name,
                              giver: giver,
                              openOnEntry: true,
                            ),
                          ),
                  ),
              ],
            );
          },
        ),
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
                        subtitle: person.guardianName == null
                            ? null
                            : Text('A cargo de ${person.guardianName}'),
                      ),
                      if (person.ownerUid == widget.uid)
                        TocoNavigationRow(
                          icon: Icons.favorite_border,
                          label: 'Gustos y preferencias',
                          onTap: busy
                              ? null
                              : () => _open(
                                  GiftPreferencesPage(
                                    repository: widget.repository.participation,
                                    groupId: widget.groupId,
                                    exchangeId: widget.exchangeId,
                                    person: person,
                                    editable: exchange.status.isEditable,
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
            ],
          ),
        ),
      if (group.role.canManage)
        ExchangeDrawSection(
          repository: widget.repository,
          groupId: widget.groupId,
          exchange: exchange,
          roster: roster,
          uid: widget.uid,
          onFinalized: _reload,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) =>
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
            if (snapshot.connectionState != ConnectionState.done)
              const WorkspaceNotice(busy: true)
            else if (snapshot.data case final data?)
              ..._content(data.$1, data.$2, data.$3)
            else
              WorkspaceNotice(
                message: workspaceMessage(snapshot.error!),
                onRetry: _reload,
              ),
          ],
        ),
      );
}
