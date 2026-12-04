import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../models/exchange_participation.dart';
import '../repositories/exchange_participation_repository.dart';

class ExchangeParticipantsPage extends StatefulWidget {
  const ExchangeParticipantsPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    required this.uid,
    super.key,
  });

  final ExchangeParticipationRepository repository;
  final String groupId;
  final String exchangeId;
  final String uid;

  @override
  State<ExchangeParticipantsPage> createState() =>
      _ExchangeParticipantsPageState();
}

class _ExchangeParticipantsPageState extends State<ExchangeParticipantsPage>
    with WorkspaceAction<ExchangeParticipantsPage> {
  late Future<ExchangeRoster> _roster = _load();
  Set<String>? _selection;

  Future<ExchangeRoster> _load() =>
      widget.repository.loadRoster(widget.groupId, widget.exchangeId);

  void _reload() {
    final next = _load();
    setState(() {
      _selection = null;
      _roster = next;
    });
  }

  Future<void> _save(Set<String> add, Set<String> remove) => act(() async {
    try {
      await widget.repository.saveSelection(
        widget.groupId,
        widget.exchangeId,
        add: add,
        remove: remove,
      );
    } catch (_) {
      if (mounted) _reload();
      throw const WorkspaceFailure(
        'No se guardó toda la selección. Revisa los cambios aplicados e inténtalo de nuevo.',
      );
    }
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
    }
  });

  List<Widget> _choices(ExchangeRoster roster) {
    final selected = _selection ?? roster.registeredIds;
    final ids = roster.eligible.map((person) => person.id).toSet();
    final all = selected.containsAll(ids);
    final add = selected.difference(roster.registeredIds);
    final remove = roster.registeredIds.difference(selected);
    return [
      WorkspaceHeading('Participantes seleccionados (${selected.length})'),
      if (ids.isEmpty)
        const Text('Todavía no hay personas elegibles en el grupo.')
      else
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: busy
                ? null
                : () => setState(() => _selection = all ? {} : ids),
            child: Text(all ? 'Quitar selección' : 'Seleccionar a todos'),
          ),
        ),
      for (final person in roster.eligible)
        CheckboxListTile(
          value: selected.contains(person.id),
          onChanged: busy
              ? null
              : (checked) => setState(() {
                  final next = {...selected};
                  if (checked == true) {
                    next.add(person.id);
                  } else {
                    next.remove(person.id);
                  }
                  _selection = next;
                }),
          title: Text(person.displayName),
          subtitle: Text(
            person.kind == ExchangeParticipantKind.linked
                ? 'Persona a cargo'
                : person.ownerUid == widget.uid
                ? 'Tú'
                : 'Integrante del grupo',
          ),
        ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: busy || (add.isEmpty && remove.isEmpty)
            ? null
            : () => _save(add, remove),
        child: const Text('Guardar selección'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ExchangeRoster>(
    future: _roster,
    builder: (context, snapshot) => PopScope(
      canPop: !busy,
      child: WorkspacePage(
        title: 'Seleccionar participantes',
        wrapTitle: true,
        children: [
          WorkspaceNotice(message: failure, busy: busy),
          if (snapshot.connectionState != ConnectionState.done) ...[
            if (!busy) const WorkspaceNotice(busy: true),
          ] else if (snapshot.hasError)
            WorkspaceNotice(
              message: workspaceMessage(snapshot.error!),
              onRetry: _reload,
            )
          else
            ..._choices(snapshot.data!),
        ],
      ),
    ),
  );
}
