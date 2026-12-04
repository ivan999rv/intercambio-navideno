import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../models/exchange_budget.dart';
import '../models/exchange_participation.dart';
import '../models/gift_exchange.dart';
import '../widgets/exchange_draw_section.dart';
import 'administrative_draw_page.dart';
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
      WorkspaceHeading(exchange.name),
      Text(group.group.name),
      const SizedBox(height: 12),
      WorkspaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(exchange.status.label),
            const SizedBox(height: 8),
            const Text('Fecha de entrega de regalos'),
            Text(
              MaterialLocalizations.of(context).formatFullDate(exchange.date),
            ),
            const SizedBox(height: 8),
            Text(ExchangeBudget.label(exchange.budgetCents)),
            if (exchange.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(exchange.description),
            ],
          ],
        ),
      ),
      WorkspaceNotice(message: failure, busy: busy),
      if (canEdit)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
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
              child: const Text('Seleccionar participantes'),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _open(
                      ExchangeFormPage(
                        repository: widget.repository,
                        groupId: widget.groupId,
                        creatorUid: widget.uid,
                        existing: exchange,
                      ),
                      message: 'Intercambio actualizado.',
                    ),
              child: const Text('Editar intercambio'),
            ),
            TextButton(
              onPressed: busy ? null : () => _cancel(exchange),
              child: const Text('Cancelar intercambio'),
            ),
          ],
        ),
      WorkspaceHeading('Participantes registrados (${registered.length})'),
      if (registered.isEmpty)
        const Text('Aún no hay participantes registrados.'),
      for (final person in registered)
        WorkspaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                person.displayName,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (person.ownerUid == widget.uid)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _open(
                          GiftPreferencesPage(
                            repository: widget.repository.participation,
                            groupId: widget.groupId,
                            exchangeId: widget.exchangeId,
                            person: person,
                            editable: exchange.status.isEditable,
                          ),
                          message: 'Preferencias guardadas.',
                        ),
                  child: const Text('Gustos y preferencias'),
                ),
              if (drawResults != null && drawn && person.ownerUid == widget.uid)
                FilledButton.tonal(
                  onPressed: busy
                      ? null
                      : () => _open(
                          PersonalDrawPage(
                            repository: drawResults,
                            groupId: widget.groupId,
                            exchangeId: widget.exchangeId,
                            giver: (id: person.id, name: person.displayName),
                          ),
                        ),
                  child: const Text('¿Quién te Tocó?'),
                ),
            ],
          ),
        ),
      if (group.role.canManage)
        ExchangeDrawSection(
          repository: widget.repository,
          groupId: widget.groupId,
          exchange: exchange,
          roster: roster,
          onFinalized: _reload,
        ),
      if (group.role.canManage && drawn && drawResults != null)
        OutlinedButton.icon(
          onPressed: busy
              ? null
              : () => _open(
                  AdministrativeDrawPage(
                    repository: drawResults,
                    groupId: widget.groupId,
                    exchangeId: widget.exchangeId,
                  ),
                ),
          icon: const Icon(Icons.visibility_outlined),
          label: const Text('Revelación administrativa'),
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: busy ? null : _reload,
          child: const Text('Actualizar'),
        ),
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
