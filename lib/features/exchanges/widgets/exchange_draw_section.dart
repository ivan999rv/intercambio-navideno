import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/repositories/workspace_repository.dart';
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
    required this.onRestrictions,
    required this.onParticipants,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId;
  final GiftExchange exchange;
  final ExchangeRoster roster;
  final String uid;
  final VoidCallback? onFinalized;
  final VoidCallback onRestrictions, onParticipants;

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

  @override
  void didUpdateWidget(ExchangeDrawSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roster != widget.roster ||
        oldWidget.exchange.id != widget.exchange.id) {
      _restrictions = _load();
    }
  }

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

  Future<void> _runDraw(
    DrawPreparation setup, {
    bool publish = false,
    int? pending,
  }) async {
    if (busy || _dialogOpen) return;
    _dialogOpen = true;
    try {
      setState(() => _feedback = null);
      final count = setup.roster.registeredIds.length;
      if (count < 2 || count > DrawEngine.maxParticipants) {
        await _adjust(
          'Selecciona entre 2 y ${DrawEngine.maxParticipants} participantes.',
        );
        return;
      }
      final results = widget.repository.drawResults;
      if (results != null && publish) {
        final current = await _readPreparation();
        if (!setup.matches(current)) {
          throw const WorkspaceFailure(
            'El intercambio cambió. Revisa su configuración antes de confirmar.',
          );
        }
        final check = await results.validate(widget.groupId, setup.exchange.id);
        if (!mounted) return;
        if (!check.feasible) {
          await _adjust(
            check.blockedNames.isEmpty
                ? 'Con los participantes y las restricciones actuales no existe una asignación completa. Revisa las combinaciones bloqueadas o cambia la selección.'
                : 'No hay destinatarios disponibles para ${check.blockedNames.join(', ')} con las restricciones actuales.',
          );
          return;
        }
      }
      if (!mounted) return;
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
        final service = results!;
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
                await service.finalize(groupId, exchange.id);
              },
              ownGift: own == null
                  ? null
                  : (_) => PersonalDrawPage(
                      repository: service,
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
    } on WorkspaceFailure catch (error) {
      if (!mounted) return;
      if (error.reason == 'participant-count') {
        await _adjust(error.message);
      } else {
        setState(() => _feedback = error.message);
      }
    } catch (error) {
      if (mounted) setState(() => _feedback = workspaceMessage(error));
    } finally {
      if (mounted) setState(() => _dialogOpen = false);
    }
  }

  Future<void> _adjust(String message) async {
    final action = await showDialog<int>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        backgroundColor: TocoPalette.ivory,
        icon: const Icon(Icons.alt_route_outlined, color: TocoPalette.cherry),
        title: const Text('Necesitamos ajustar el sorteo'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Volver'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(1),
            child: const Text('Revisar restricciones'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(2),
            child: const Text('Modificar participantes'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 1) widget.onRestrictions();
    if (action == 2) widget.onParticipants();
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
    final canSimulate =
        names.length >= 2 && names.length <= DrawEngine.maxParticipants;
    return [
      if (enabled)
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
                  canSimulate
                      ? 'Listo para validar'
                      : 'Configuración pendiente',
                ),
              ),
              if (!serverAvailable)
                const Text(
                  'El sorteo definitivo requiere el servicio de sorteo.',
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
                onPressed: busy || _dialogOpen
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
    ];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Set<DrawRestriction>>(
    future: _restrictions,
    builder: (context, snapshot) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
