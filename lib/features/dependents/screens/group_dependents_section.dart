import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../models/dependent_profile.dart';
import '../repositories/dependents_repository.dart';

class GroupDependentsSection extends StatefulWidget {
  const GroupDependentsSection({
    required this.repository,
    required this.groupId,
    super.key,
  });

  final DependentsRepository repository;
  final String groupId;

  @override
  State<GroupDependentsSection> createState() => _GroupDependentsSectionState();
}

class _GroupDependentsSectionState extends State<GroupDependentsSection> {
  late Future<List<LinkedParticipant>> _participants = _load();

  Future<List<LinkedParticipant>> _load() =>
      widget.repository.listGroupParticipants(widget.groupId);

  void _reload() {
    final next = _load();
    setState(() {
      _participants = next;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<LinkedParticipant>>(
    future: _participants,
    builder: (context, snapshot) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const WorkspaceHeading('Personas vinculadas al grupo'),
        if (snapshot.connectionState != ConnectionState.done)
          const WorkspaceNotice(busy: true)
        else if (snapshot.hasError)
          WorkspaceNotice(
            message: workspaceMessage(snapshot.error!),
            onRetry: _reload,
          )
        else ...[
          if (snapshot.data!.isEmpty)
            const Text(
              'Este grupo todavía no tiene personas vinculadas disponibles.',
            ),
          for (final participant in snapshot.data!)
            WorkspaceCard(child: Text(participant.displayName)),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: _reload,
              child: const Text('Actualizar personas vinculadas'),
            ),
          ),
        ],
      ],
    ),
  );
}
