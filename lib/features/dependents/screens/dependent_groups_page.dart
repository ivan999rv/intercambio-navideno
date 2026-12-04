import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../models/dependent_profile.dart';
import '../repositories/dependents_repository.dart';

class DependentGroupsPage extends StatefulWidget {
  const DependentGroupsPage({
    required this.repository,
    required this.uid,
    required this.profile,
    required this.loadGroups,
    super.key,
  });

  final DependentsRepository repository;
  final String uid;
  final DependentProfile profile;
  final Future<List<FamilyGroup>> Function() loadGroups;

  @override
  State<DependentGroupsPage> createState() => _DependentGroupsPageState();
}

class _DependentGroupsPageState extends State<DependentGroupsPage>
    with WorkspaceAction<DependentGroupsPage> {
  late Future<(List<FamilyGroup>, Set<String>)> _data = _load();

  Future<(List<FamilyGroup>, Set<String>)> _load() => (
    widget.loadGroups(),
    widget.repository.linkedGroups(widget.uid, widget.profile.id),
  ).wait;

  void _reload() {
    final next = _load();
    setState(() {
      _data = next;
    });
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _link(FamilyGroup group) => act(() async {
    await widget.repository.linkDependent(
      widget.uid,
      widget.profile.id,
      group.id,
    );
    if (!mounted) return;
    _reload();
    _notice('Perfil vinculado a ${group.name}.');
  });

  Future<void> _synchronize() => act(() async {
    await widget.repository.synchronizeDependent(widget.uid, widget.profile.id);
    if (mounted) _notice('Vínculos sincronizados.');
  });

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<(List<FamilyGroup>, Set<String>)>(
        future: _data,
        builder: (context, snapshot) => WorkspacePage(
          title: 'Grupos vinculados',
          maxWidth: 580,
          children: [
            WorkspaceHeading(widget.profile.displayName),
            WorkspaceNotice(message: failure, busy: busy),
            if (snapshot.connectionState != ConnectionState.done)
              const WorkspaceNotice(busy: true)
            else if (snapshot.hasError)
              WorkspaceNotice(
                message: workspaceMessage(snapshot.error!),
                onRetry: _reload,
              )
            else ...[
              if (snapshot.data!.$1.isEmpty)
                const Text('Únete a un grupo para vincular este perfil.'),
              for (final group in snapshot.data!.$1)
                WorkspaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(group.name),
                      if (snapshot.data!.$2.contains(group.id))
                        const Text('Vinculado')
                      else
                        OutlinedButton(
                          onPressed: busy ? null : () => _link(group),
                          child: const Text('Vincular a este grupo'),
                        ),
                    ],
                  ),
                ),
              if (snapshot.data!.$2.isNotEmpty)
                TextButton(
                  onPressed: busy ? null : _synchronize,
                  child: const Text('Sincronizar vínculos'),
                ),
            ],
          ],
        ),
      );
}
