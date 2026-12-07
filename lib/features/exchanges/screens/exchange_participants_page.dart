import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/profile_avatar_badge.dart';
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
  String _search = '';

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
    } on WorkspaceFailure {
      rethrow;
    } catch (_) {
      if (mounted) _reload();
      throw const WorkspaceFailure(
        'No pudimos confirmar la selección. Revisa la lista antes de repetir el cambio.',
      );
    }
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
    }
  });

  List<Widget> _choices(ExchangeRoster roster) {
    final selected = _selection ?? roster.registeredIds;
    final ids = roster.eligible.map((person) => person.id).toSet();
    final visible = roster.eligible
        .where(
          (person) =>
              person.displayName.toLowerCase().contains(_search) ||
              (person.guardianName?.toLowerCase().contains(_search) ?? false),
        )
        .toList();
    final all = selected.containsAll(ids);
    final add = selected.difference(roster.registeredIds);
    final remove = roster.registeredIds.difference(selected);
    return [
      TocoSectionTitle('Participantes seleccionados (${selected.length})'),
      if (ids.isEmpty)
        const TocoEmptyState(
          icon: Icons.group_off_outlined,
          title: 'Sin personas elegibles',
          message: 'Solo aparecen integrantes y personas con una vinculación activa.',
        )
      else ...[
        const Text('Buscar por nombre'),
        const SizedBox(height: TocoSpace.xs),
        Semantics(
          label: 'Buscar por nombre',
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search)),
            onChanged: (value) =>
                setState(() => _search = value.trim().toLowerCase()),
          ),
        ),
        TocoNavigationRow(
          icon: all ? Icons.deselect : Icons.select_all,
          label: all ? 'Quitar selección' : 'Seleccionar a todos',
          onTap: busy
              ? null
              : () => setState(() => _selection = all ? {} : ids),
        ),
        const SizedBox(height: TocoSpace.sm),
      ],
      if (visible.isEmpty && ids.isNotEmpty)
        const TocoEmptyState(
          icon: Icons.search_off,
          title: 'Sin coincidencias',
          message: 'Prueba con otro nombre. Tu selección se conserva.',
        ),
      if (visible.isNotEmpty)
        WorkspaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, person) in visible.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 12, endIndent: 12),
                CheckboxListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: TocoSpace.md,
                  ),
                  secondary: ProfileAvatarBadge(
                    name: person.displayName,
                    size: 36,
                    avatar: person.kind == ExchangeParticipantKind.linked
                        ? ProfileAvatar.gold
                        : ProfileAvatar.cherry,
                  ),
                  selectedTileColor: TocoPalette.ivory,
                  selected: selected.contains(person.id),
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
                        ? (person.guardianName == null
                              ? 'Persona a cargo'
                              : 'A cargo de ${person.guardianName}')
                        : person.ownerUid == widget.uid
                        ? 'Tú'
                        : 'Integrante con cuenta propia',
                  ),
                ),
              ],
            ],
          ),
        ),
      const SizedBox(height: 12),
      TocoActionButton(
        icon: Icons.check,
        label: 'Guardar selección',
        primary: true,
        onPressed: busy || (add.isEmpty && remove.isEmpty)
            ? null
            : () => _save(add, remove),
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
