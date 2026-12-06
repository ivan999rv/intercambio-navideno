import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../../profiles/profile_avatar_badge.dart';
import '../models/draw_restriction.dart';
import '../models/exchange_budget.dart';
import '../models/exchange_participation.dart';
import '../models/gift_exchange.dart';
import '../services/draw_engine.dart';
import '../services/draw_simulation.dart';
import '../screens/draw_progress_page.dart';
import '../screens/personal_draw_page.dart';

class ExchangeDrawSection extends StatefulWidget {
  const ExchangeDrawSection({
    required this.repository,
    required this.groupId,
    required this.exchange,
    required this.roster,
    required this.uid,
    this.onFinalized,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId;
  final GiftExchange exchange;
  final ExchangeRoster roster;
  final String uid;
  final VoidCallback? onFinalized;

  @override
  State<ExchangeDrawSection> createState() => _ExchangeDrawSectionState();
}

class _ExchangeDrawSectionState extends State<ExchangeDrawSection>
    with WorkspaceAction<ExchangeDrawSection> {
  final _simulation = DrawSimulation();
  late Future<Set<DrawRestriction>> _restrictions = _load();
  late final _pending = widget.repository.inclusion?.watchPending(
    widget.groupId,
  );
  bool _dialogOpen = false;
  String? _feedback;

  Future<Set<DrawRestriction>> _load() => widget.repository.participation
      .listRestrictions(widget.groupId, widget.exchange.id);

  void _reload() {
    final next = _load();
    setState(() {
      _restrictions = next;
    });
  }

  Future<DrawPreparation> _readPreparation() async {
    final repository = widget.repository;
    final groupId = widget.groupId;
    final exchangeId = widget.exchange.id;
    final (exchange, roster, restrictions) = await (
      repository.getExchange(groupId, exchangeId),
      repository.participation.loadRoster(groupId, exchangeId),
      _load(),
    ).wait;
    return DrawPreparation(exchange, roster, restrictions);
  }

  Future<void> _change(Future<void> Function() operation) => act(() async {
    _feedback = null;
    try {
      await operation();
    } finally {
      if (mounted) _reload();
    }
  });

  Future<void> _add(Set<DrawRestriction> existing) async {
    if (busy || _dialogOpen) return;
    _dialogOpen = true;
    try {
      final selected = await showDialog<Set<DrawRestriction>>(
        context: context,
        useRootNavigator: false,
        builder: (_) => _RestrictionDialog(widget.roster.registered.toList()),
      );
      if (selected == null || !mounted) return;
      final missing = selected.difference(existing);
      if (missing.isEmpty) {
        setState(() {
          failure = null;
          _feedback = 'La restricción ya existe.';
        });
        return;
      }
      await _change(
        () => widget.repository.participation.addRestrictions(
          widget.groupId,
          widget.exchange.id,
          missing,
        ),
      );
    } finally {
      _dialogOpen = false;
    }
  }

  Future<void> _runDraw(
    DrawPreparation setup, {
    bool publish = false,
    int? pending,
  }) async {
    if (busy || _dialogOpen) return;
    _dialogOpen = true;
    try {
      final exchange = setup.exchange;
      final confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: Text(publish ? 'Realizar sorteo' : 'Simular sorteo'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                exchange.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Participantes elegibles: ${setup.roster.registeredIds.length}',
              ),
              Text('Restricciones aplicables: ${setup.applicable.length}'),
              Text(
                'Entrega: ${MaterialLocalizations.of(context).formatFullDate(exchange.date)}',
              ),
              Text(ExchangeBudget.label(exchange.budgetCents)),
              if (publish && _pending != null) _pendingNote(pending),
              const SizedBox(height: 12),
              Text(
                publish
                    ? 'Las asignaciones quedarán guardadas y no podrán modificarse mediante la edición del intercambio.'
                    : 'La simulación comprueba si existe una asignación válida.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(
                publish ? 'Confirmar sorteo' : 'Confirmar simulación',
              ),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      if (publish) {
        final results = widget.repository.drawResults!;
        final groupId = widget.groupId;
        final own = setup.roster.registered
            .where(
              (person) =>
                  person.kind == ExchangeParticipantKind.account &&
                  person.ownerUid == widget.uid,
            )
            .firstOrNull;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => DrawProgressPage(
              exchangeName: exchange.name,
              publish: () async {
                final current = await _readPreparation();
                if (current.exchange.status != ExchangeStatus.drawn &&
                    !setup.matches(current)) {
                  throw const WorkspaceFailure(
                    'El intercambio cambió. Actualiza los datos antes de confirmar.',
                  );
                }
                await results.finalize(groupId, exchange.id);
              },
              ownGift: own == null
                  ? null
                  : (_) => PersonalDrawPage(
                      repository: results,
                      groupId: groupId,
                      exchangeId: exchange.id,
                      exchangeName: exchange.name,
                      giver: (id: own.id, name: own.displayName),
                    ),
            ),
          ),
        );
        if (mounted) widget.onFinalized?.call();
        return;
      }
      await act(() async {
        _feedback = null;
        final result = await _simulation.run(setup, _readPreparation);
        if (!mounted) return;
        setState(
          () => _feedback = switch (result) {
            DrawSimulationResult.feasible => 'La simulación encontró una asignación válida. No se guardaron resultados.',
            DrawSimulationResult.impossible => 'No hay una asignación que respete todas las restricciones. Puedes revisar las restricciones y volver a simular.',
            DrawSimulationResult.changed => 'Cambió el intercambio, sus participantes o sus restricciones. Actualiza los datos antes de volver a simular.',
            DrawSimulationResult.unavailable =>
              'El intercambio no admite una simulación en este momento.',
            DrawSimulationResult.busy => 'Ya hay una simulación en curso.',
          },
        );
      });
    } finally {
      _dialogOpen = false;
    }
  }

  Widget _pendingNote(int? count) => Padding(
    padding: const EdgeInsets.only(top: TocoSpace.sm),
    child: Text(switch (count) {
      null => 'No se pudo confirmar el número de incorporaciones pendientes.',
      0 => 'El grupo está al día con las solicitudes de incorporación.',
      1 => 'Hay una solicitud de incorporación pendiente en el grupo. No se cuenta como participante del sorteo.',
      _ =>
        'Hay $count solicitudes de incorporación pendientes en el grupo. No se cuentan como participantes del sorteo.',
    }),
  );

  List<Widget> _content(Set<DrawRestriction> restrictions, int? pending) {
    final roster = widget.roster;
    final names = {
      for (final person in roster.registered) person.id: person.displayName,
    };
    final setup = DrawPreparation(widget.exchange, roster, restrictions);
    final enabled = widget.exchange.status.isEditable;
    final serverAvailable = widget.repository.drawResults != null;
    final closed = widget.exchange.status == ExchangeStatus.closed;
    final canSimulate =
        names.length >= 2 && names.length <= DrawEngine.maxParticipants;
    final ordered = restrictions.toList()
      ..sort((a, b) => a.documentId.compareTo(b.documentId));
    final displayed = <DrawRestriction>{};
    return [
      if (ordered.isEmpty)
        const TocoEmptyState(
          icon: Icons.alt_route_outlined,
          title: 'Sin restricciones',
          message: 'Puedes indicar quién no puede regalarle a quién.',
        ),
      for (final edge in ordered)
        if (displayed.add(edge))
          WorkspaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _RestrictionPair(
                  giver: names[edge.giverId],
                  recipient: names[edge.recipientId],
                  both:
                      restrictions.contains((
                        giverId: edge.recipientId,
                        recipientId: edge.giverId,
                      )) &&
                      displayed.add((
                        giverId: edge.recipientId,
                        recipientId: edge.giverId,
                      )),
                ),
                if (!names.containsKey(edge.giverId) ||
                    !names.containsKey(edge.recipientId))
                  const Text(
                    'Esta restricción no se aplica a la selección actual.',
                  ),
                if (enabled)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(
                      children: [
                        IconButton(
                          onPressed: busy ? null : () => _remove(edge),
                          tooltip: 'Eliminar restricción',
                          icon: const Icon(Icons.delete_outline),
                        ),
                        if (restrictions.contains((
                          giverId: edge.recipientId,
                          recipientId: edge.giverId,
                        )))
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => _remove((
                                    giverId: edge.recipientId,
                                    recipientId: edge.giverId,
                                  )),
                            child: const Text('Eliminar sentido inverso'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      if (enabled) ...[
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TocoActionButton(
            icon: Icons.add,
            label: 'Agregar restricción',
            onPressed: busy || names.length < 2
                ? null
                : () => _add(restrictions),
          ),
        ),
        const SizedBox(height: TocoSpace.lg),
        WorkspaceCard(
          tint: TocoPalette.ivory,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TocoItemHeading(
                leading: const TocoIconBadge(icon: Icons.checklist_outlined),
                title: 'Resumen previo al sorteo',
                subtitle: Text(widget.exchange.name),
              ),
              const SizedBox(height: TocoSpace.md),
              TocoMetaLine(
                Icons.event_outlined,
                'Entrega: ${MaterialLocalizations.of(context).formatFullDate(widget.exchange.date)}',
              ),
              TocoMetaLine(
                Icons.payments_outlined,
                'Presupuesto: ${ExchangeBudget.label(widget.exchange.budgetCents)}',
              ),
              TocoMetaLine(
                Icons.groups_outlined,
                'Participantes registrados: ${names.length}',
              ),
              TocoMetaLine(
                Icons.alt_route_outlined,
                'Restricciones aplicables: ${setup.applicable.length} de ${restrictions.length}',
              ),
              const SizedBox(height: TocoSpace.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TocoStatusBadge(
                  closed && canSimulate
                      ? 'Listo para validar'
                      : 'Configuración pendiente',
                ),
              ),
              if (!serverAvailable)
                const Text(
                  'El sorteo definitivo requiere el servicio de sorteo.',
                ),
              if (!closed)
                const Text(
                  'Cierra las inscripciones para realizar el sorteo definitivo.',
                ),
              if (!canSimulate)
                const Text(
                  'Registra entre 2 y ${DrawEngine.maxParticipants} participantes.',
                ),
              if (_pending != null) _pendingNote(pending),
              const SizedBox(height: TocoSpace.md),
              TocoActionButton(
                icon: Icons.casino_outlined,
                label: 'Realizar sorteo',
                primary: true,
                onPressed: busy || !canSimulate || (serverAvailable && !closed)
                    ? null
                    : () => _runDraw(
                        setup,
                        publish: serverAvailable,
                        pending: pending,
                      ),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  void _remove(DrawRestriction edge) => _change(
    () => widget.repository.participation.removeRestriction(
      widget.groupId,
      widget.exchange.id,
      edge,
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Set<DrawRestriction>>(
    future: _restrictions,
    builder: (context, snapshot) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TocoSectionTitle('Restricciones del sorteo'),
        WorkspaceNotice(message: failure ?? _feedback, busy: busy),
        if (snapshot.connectionState != ConnectionState.done) ...[
          if (!busy) const WorkspaceNotice(busy: true),
        ] else if (snapshot.hasError)
          WorkspaceNotice(
            message: workspaceMessage(snapshot.error!),
            onRetry: _reload,
          )
        else
          StreamBuilder(
            stream: widget.exchange.status.isEditable ? _pending : null,
            builder: (context, pending) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _content(snapshot.data!, pending.data?.length),
            ),
          ),
      ],
    ),
  );
}

class _RestrictionPair extends StatelessWidget {
  const _RestrictionPair({
    required this.giver,
    required this.recipient,
    required this.both,
  });
  final String? giver, recipient;
  final bool both;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _person(giver),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: TocoSpace.xs),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                both ? Icons.swap_vert : Icons.arrow_downward,
                color: TocoPalette.cherry,
              ),
            ),
            const SizedBox(width: TocoSpace.sm),
            Expanded(
              child: Text(
                both ? 'No pueden regalarse entre sí' : 'No puede regalar a',
              ),
            ),
          ],
        ),
      ),
      _person(recipient),
    ],
  );

  Widget _person(String? value) {
    final name = value ?? 'Participante no disponible';
    return Row(
      children: [
        ProfileAvatarBadge(name: name, size: 32),
        const SizedBox(width: TocoSpace.sm),
        Expanded(child: Text(name)),
      ],
    );
  }
}

class _RestrictionDialog extends StatefulWidget {
  const _RestrictionDialog(this.people);

  final List<ExchangeParticipant> people;

  @override
  State<_RestrictionDialog> createState() => _RestrictionDialogState();
}

class _RestrictionDialogState extends State<_RestrictionDialog> {
  String? _giver;
  String? _recipient;
  bool _bothDirections = false;

  Widget _personField(String label, ValueChanged<String?> onChanged) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      const SizedBox(height: TocoSpace.xs),
      Semantics(
        label: label,
        child: DropdownButtonFormField<String>(
          isExpanded: true,
          menuMaxHeight: 340,
          decoration: const InputDecoration(),
          items: [
            for (final person in widget.people)
              DropdownMenuItem(
                value: person.id,
                child: Text(
                  person.displayName,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final giver = _giver;
    final recipient = _recipient;
    final matches = giver != null && giver == recipient;
    return AlertDialog(
      title: const Text('Agregar restricción'),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _personField(
              'Participante que regala',
              (id) => setState(() => _giver = id),
            ),
            const SizedBox(height: 12),
            _personField(
              'No puede regalar a',
              (id) => setState(() => _recipient = id),
            ),
            if (matches)
              const WorkspaceNotice(message: 'Elige a dos personas distintas.'),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Aplicar en ambos sentidos'),
              value: _bothDirections,
              onChanged: (value) =>
                  setState(() => _bothDirections = value ?? false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: giver == null || recipient == null || matches
              ? null
              : () => Navigator.of(context).pop(<DrawRestriction>{
                  (giverId: giver, recipientId: recipient),
                  if (_bothDirections) (giverId: recipient, recipientId: giver),
                }),
          child: const Text('Guardar restricción'),
        ),
      ],
    );
  }
}
