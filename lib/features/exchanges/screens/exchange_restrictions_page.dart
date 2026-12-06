import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../../profiles/profile_avatar_badge.dart';
import '../models/draw_restriction.dart';
import '../models/exchange_participation.dart';
import '../models/gift_exchange.dart';

class ExchangeRestrictionsPage extends StatefulWidget {
  const ExchangeRestrictionsPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    required this.uid,
    super.key,
  });

  final WorkspaceRepository repository;
  final String groupId, exchangeId, uid;

  @override
  State<ExchangeRestrictionsPage> createState() =>
      _ExchangeRestrictionsPageState();
}

class _ExchangeRestrictionsPageState extends State<ExchangeRestrictionsPage>
    with WorkspaceAction<ExchangeRestrictionsPage> {
  late final _access = widget.repository.watchGroupAccess(
    widget.groupId,
    widget.uid,
  );
  Future<(GiftExchange, ExchangeRoster, Set<DrawRestriction>)>? _data;

  Future<(GiftExchange, ExchangeRoster, Set<DrawRestriction>)> _load() {
    final request = _readRestrictions();
    request.ignore();
    return request;
  }

  Future<(GiftExchange, ExchangeRoster, Set<DrawRestriction>)>
  _readRestrictions() => (
    widget.repository.getExchange(widget.groupId, widget.exchangeId),
    widget.repository.participation.loadRoster(
      widget.groupId,
      widget.exchangeId,
    ),
    widget.repository.participation.listRestrictions(
      widget.groupId,
      widget.exchangeId,
    ),
  ).wait;

  void _reload() => setState(() {
    failure = null;
    _data = _load();
  });

  DrawRestriction _reverse(DrawRestriction edge) =>
      (giverId: edge.recipientId, recipientId: edge.giverId);

  Future<void> _save(
    Set<DrawRestriction> previous,
    Set<DrawRestriction> next,
  ) => act(() async {
    final current = await _data;
    if (current == null || !mounted) return;

    await widget.repository.participation.replaceRestrictions(
      widget.groupId,
      widget.exchangeId,
      remove: previous,
      add: next,
    );
    if (!mounted || _data == null) return;
    setState(() {
      _data = Future.value((
        current.$1,
        current.$2,
        {...current.$3.difference(previous), ...next},
      ));
    });
  });

  Future<void> _confirmRemove(Set<DrawRestriction> edges) async {
    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar restricción?'),
        scrollable: true,
        content: Text(
          edges.length == 2
              ? 'El sorteo volverá a permitir que estas personas se regalen en ambos sentidos.'
              : 'El sorteo volverá a permitir esta dirección.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Eliminar restricción'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _save(edges, {});
  }

  Future<void> _edit(
    List<ExchangeParticipant> people,
    Set<DrawRestriction> restrictions, {
    DrawRestriction? edge,
    bool both = false,
  }) async {
    final previous = {?edge, if (edge != null && both) _reverse(edge)};
    final chosen = await showDialog<Set<DrawRestriction>>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _RestrictionDialog(people, edge: edge, both: both),
    );
    if (chosen == null || !mounted) return;
    final addition = chosen.difference(restrictions.difference(previous));
    if (addition.length == previous.length && previous.containsAll(addition)) {
      if (edge == null) setState(() => failure = 'La restricción ya existe.');
      return;
    }
    await _save(previous, addition);
  }

  List<Widget> _content(
    GiftExchange exchange,
    ExchangeRoster roster,
    Set<DrawRestriction> restrictions,
  ) {
    final people = roster.registered.toList();
    final names = {for (final person in people) person.id: person.displayName};
    final ordered = restrictions.toList()
      ..sort((a, b) => a.documentId.compareTo(b.documentId));
    final displayed = <DrawRestriction>{};
    final editable = exchange.status.isEditable;
    return [
      WorkspaceCard(
        tint: TocoPalette.cherry,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              exchange.name,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: TocoPalette.white),
            ),
            const SizedBox(height: TocoSpace.sm),
            const Text(
              'Indica quién no puede regalarle a quién. Una restricción puede aplicarse en una dirección o en ambas.',
              style: TextStyle(color: TocoPalette.white),
            ),
            const SizedBox(height: TocoSpace.md),
            TocoStatusBadge(
              '${ordered.length} ${ordered.length == 1 ? 'dirección restringida' : 'direcciones restringidas'}',
              color: TocoPalette.goldInk,
              background: TocoPalette.goldSoft,
            ),
          ],
        ),
      ),
      WorkspaceNotice(
        message: failure,
        busy: busy,
        onRetry: failure != null && !busy ? _reload : null,
      ),
      if (!editable) const Text('Consulta de solo lectura.'),
      if (editable) ...[
        const SizedBox(height: TocoSpace.md),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TocoActionButton(
            icon: Icons.add,
            label: 'Agregar restricción',
            primary: true,
            onPressed: busy || people.length < 2
                ? null
                : () => _edit(people, restrictions),
          ),
        ),
        const SizedBox(height: TocoSpace.md),
      ],
      if (ordered.isEmpty)
        TocoEmptyState(
          icon: Icons.alt_route_outlined,
          title: 'Sin restricciones',
          message: editable
              ? 'Puedes indicar quién no puede regalarle a quién.'
              : 'Se conserva la configuración registrada.',
        ),
      for (final edge in ordered)
        if (displayed.add(edge))
          _restrictionCard(
            edge,
            restrictions.contains(_reverse(edge)) &&
                displayed.add(_reverse(edge)),
            names,
            people,
            restrictions,
            editable,
          ),
    ];
  }

  Widget _restrictionCard(
    DrawRestriction edge,
    bool both,
    Map<String, String> names,
    List<ExchangeParticipant> people,
    Set<DrawRestriction> restrictions,
    bool editable,
  ) => WorkspaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RestrictionPair(
          giver: names[edge.giverId],
          recipient: names[edge.recipientId],
          both: both,
        ),
        if (!names.containsKey(edge.giverId) ||
            !names.containsKey(edge.recipientId))
          const Text('Esta restricción no se aplica a la selección actual.'),
        if (editable)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: TocoSpace.sm,
            children: [
              IconButton(
                tooltip: 'Editar restricción',
                onPressed: busy || people.length < 2
                    ? null
                    : () => _edit(people, restrictions, edge: edge, both: both),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'Eliminar restricción',
                onPressed: busy
                    ? null
                    : () => _confirmRemove({edge, if (both) _reverse(edge)}),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => StreamBuilder<GroupAccess?>(
    stream: _access,
    builder: (context, rights) {
      if (rights.data?.role.canManage != true) _data = null;
      return WorkspacePage(
        title: 'Restricciones',
        wrapTitle: true,
        maxWidth: 670,
        actions: [
          if (rights.data?.role.canManage == true)
            IconButton(
              onPressed: busy ? null : _reload,
              tooltip: 'Actualizar restricciones',
              icon: const Icon(Icons.refresh),
            ),
        ],
        children: [
          if (rights.connectionState == ConnectionState.waiting)
            const WorkspaceNotice(busy: true)
          else if (rights.data?.role.canManage != true)
            const WorkspaceNotice(
              message: 'Tu cuenta no tiene permiso para consultar las restricciones.',
            )
          else
            FutureBuilder<(GiftExchange, ExchangeRoster, Set<DrawRestriction>)>(
              future: _data ??= _load(),
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const WorkspaceNotice(busy: true);
                }
                if (snapshot.data case final data?) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _content(data.$1, data.$2, data.$3),
                  );
                }
                return WorkspaceNotice(
                  message: workspaceMessage(snapshot.error!),
                  onRetry: _reload,
                );
              },
            ),
        ],
      );
    },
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
  const _RestrictionDialog(this.people, {this.edge, this.both = false});

  final DrawRestriction? edge;
  final bool both;

  final List<ExchangeParticipant> people;

  @override
  State<_RestrictionDialog> createState() => _RestrictionDialogState();
}

class _RestrictionDialogState extends State<_RestrictionDialog> {
  late String? _giver = _available(widget.edge?.giverId);
  late String? _recipient = _available(widget.edge?.recipientId);
  late bool _bothDirections = widget.both;

  String? _available(String? id) =>
      widget.people.any((person) => person.id == id) ? id : null;

  Widget _personField(
    String label,
    String? selected,
    ValueChanged<String?> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      const SizedBox(height: TocoSpace.xs),
      Semantics(
        label: label,
        child: DropdownButtonFormField<String>(
          initialValue: selected,
          isExpanded: true,
          menuMaxHeight: 340,
          hint: const Text('Seleccionar participante'),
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
      title: Text(
        widget.edge == null ? 'Agregar restricción' : 'Editar restricción',
      ),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _personField(
              'Participante que regala',
              _giver,
              (id) => setState(() => _giver = id),
            ),
            const SizedBox(height: 12),
            _personField(
              'No puede regalar a',
              _recipient,
              (id) => setState(() => _recipient = id),
            ),
            if (matches)
              const WorkspaceNotice(message: 'Elige a dos personas distintas.'),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Aplicar en ambos sentidos'),
              subtitle: const Text(
                'Si está desactivado, solo se impide que la primera persona le regale a la segunda.',
              ),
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
