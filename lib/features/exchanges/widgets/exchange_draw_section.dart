import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../models/draw_restriction.dart';
import '../models/exchange_budget.dart';
import '../models/exchange_participation.dart';
import '../models/gift_exchange.dart';
import '../services/draw_engine.dart';
import '../services/draw_simulation.dart';

class ExchangeDrawSection extends StatefulWidget {
  const ExchangeDrawSection({
    required this.repository,
    required this.groupId,
    required this.exchange,
    required this.roster,
    this.onFinalized,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId;
  final GiftExchange exchange;
  final ExchangeRoster roster;
  final VoidCallback? onFinalized;

  @override
  State<ExchangeDrawSection> createState() => _ExchangeDrawSectionState();
}

class _ExchangeDrawSectionState extends State<ExchangeDrawSection>
    with WorkspaceAction<ExchangeDrawSection> {
  final _simulation = DrawSimulation();
  late Future<Set<DrawRestriction>> _restrictions = _load();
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

  Future<void> _runDraw(DrawPreparation setup, {bool publish = false}) async {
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
              if (exchange.budgetCents != null)
                Text(ExchangeBudget.label(exchange.budgetCents)),
              const SizedBox(height: 12),
              Text(
                publish
                    ? '¿Todo listo para descubrir a quién le tocó regalar? Al confirmar, se bloquearán los participantes y las restricciones.'
                    : 'La simulación comprueba si existe una asignación válida y descarta los resultados.',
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
      await act(() async {
        _feedback = null;
        if (publish) {
          if (!setup.matches(await _readPreparation())) {
            throw const WorkspaceFailure(
              'El intercambio cambió. Actualiza los datos antes de confirmar.',
            );
          }
          await widget.repository.drawResults!.finalize(
            widget.groupId,
            exchange.id,
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'El sorteo se completó. Cada persona puede abrir su regalo.',
                ),
              ),
            );
            widget.onFinalized?.call();
          }
          return;
        }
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

  List<Widget> _content(Set<DrawRestriction> restrictions) {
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
    return [
      if (ordered.isEmpty)
        const Text('Este intercambio todavía no tiene restricciones.'),
      for (final edge in ordered)
        WorkspaceCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${names[edge.giverId] ?? 'Participante no disponible'} no puede regalar a ${names[edge.recipientId] ?? 'participante no disponible'}.',
                    ),
                    if (!names.containsKey(edge.giverId) ||
                        !names.containsKey(edge.recipientId))
                      const Text(
                        'Esta restricción no se aplica a la selección actual.',
                      ),
                  ],
                ),
              ),
              if (enabled)
                IconButton(
                  onPressed: busy
                      ? null
                      : () => _change(
                          () =>
                              widget.repository.participation.removeRestriction(
                                widget.groupId,
                                widget.exchange.id,
                                edge,
                              ),
                        ),
                  tooltip: 'Eliminar restricción',
                  icon: const Icon(Icons.delete_outline),
                ),
            ],
          ),
        ),
      if (enabled) ...[
        const SizedBox(height: 8),
        TextButton(
          onPressed: busy || names.length < 2 ? null : () => _add(restrictions),
          child: const Text('Agregar restricción'),
        ),
        const SizedBox(height: 8),
        if (!serverAvailable)
          const Text(
            'Modo simulación. El sorteo definitivo requiere el servicio de sorteo.',
          )
        else if (!closed)
          const Text(
            'Cierra las inscripciones para realizar el sorteo definitivo.',
          ),
        if (!canSimulate)
          const Text(
            'Registra entre 2 y ${DrawEngine.maxParticipants} participantes para simular el sorteo.',
          ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: busy || !canSimulate || (serverAvailable && !closed)
              ? null
              : () => _runDraw(setup, publish: serverAvailable),
          child: const Text('Realizar sorteo'),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Set<DrawRestriction>>(
    future: _restrictions,
    builder: (context, snapshot) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const WorkspaceHeading('Restricciones del sorteo'),
        WorkspaceNotice(message: failure ?? _feedback, busy: busy),
        if (snapshot.connectionState != ConnectionState.done) ...[
          if (!busy) const WorkspaceNotice(busy: true),
        ] else if (snapshot.hasError)
          WorkspaceNotice(
            message: workspaceMessage(snapshot.error!),
            onRetry: _reload,
          )
        else
          ..._content(snapshot.data!),
      ],
    ),
  );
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

  Widget _personField(String label, ValueChanged<String?> onChanged) =>
      DropdownButtonFormField<String>(
        isExpanded: true,
        menuMaxHeight: 340,
        decoration: workspaceField(label),
        items: [
          for (final person in widget.people)
            DropdownMenuItem(
              value: person.id,
              child: Text(person.displayName, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged,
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
