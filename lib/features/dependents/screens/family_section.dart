import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../models/dependent_profile.dart';
import '../repositories/dependents_repository.dart';
import 'dependent_form_page.dart';
import 'dependent_groups_page.dart';
import 'dependent_intro.dart';

enum _ProfileAction { edit, groups, deactivate }

class DependentsPage extends StatefulWidget {
  const DependentsPage({
    required this.repository,
    required this.uid,
    required this.loadGroups,
    super.key,
  });

  final DependentsRepository repository;
  final String uid;
  final Future<List<FamilyGroup>> Function() loadGroups;

  @override
  State<DependentsPage> createState() => _DependentsPageState();
}

class _DependentsPageState extends State<DependentsPage>
    with WorkspaceAction<DependentsPage> {
  late Future<List<DependentProfile>> _profiles = _load();
  bool _confirmingDeactivation = false;

  Future<List<DependentProfile>> _load() =>
      widget.repository.listDependents(widget.uid);

  void _reload() {
    final next = _load();
    setState(() {
      _profiles = next;
    });
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openForm([DependentProfile? profile]) async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => DependentFormPage(
          repository: widget.repository,
          uid: widget.uid,
          profile: profile,
        ),
      ),
    );
    if (message != null && mounted) {
      _reload();
      _notice(message);
    }
  }

  void _openGroups(DependentProfile profile) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DependentGroupsPage(
          repository: widget.repository,
          uid: widget.uid,
          profile: profile,
          loadGroups: widget.loadGroups,
        ),
      ),
    );
  }

  Future<void> _deactivate(DependentProfile profile) async {
    if (busy || _confirmingDeactivation) return;
    _confirmingDeactivation = true;
    try {
      final confirm = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: const Text('¿Desactivar el perfil?'),
          content: Text(
            '${profile.displayName} dejará de estar disponible en sus grupos.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Desactivar'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
      await act(() async {
        await widget.repository.deactivateDependent(widget.uid, profile.id);
        if (!mounted) return;
        _reload();
        _notice('Perfil desactivado.');
      });
    } finally {
      _confirmingDeactivation = false;
    }
  }

  void _selectAction(_ProfileAction action, DependentProfile profile) {
    switch (action) {
      case _ProfileAction.edit:
        _openForm(profile);
      case _ProfileAction.groups:
        _openGroups(profile);
      case _ProfileAction.deactivate:
        _deactivate(profile);
    }
  }

  Widget _card(DependentProfile profile) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return WorkspaceCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            backgroundColor: colors.surfaceContainerHighest,
            foregroundColor: colors.onSurfaceVariant,
            child: const Icon(Icons.person_outline),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(profile.displayName, style: theme.textTheme.titleMedium),
                  if (profile.age case final age?)
                    Text(age == 1 ? '1 año' : '$age años'),
                  const SizedBox(height: 4),
                  Text(
                    profile.active ? 'Perfil activo' : 'Perfil desactivado',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: profile.active
                          ? colors.secondary
                          : colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          WorkspaceMenu<_ProfileAction>(
            label: 'Acciones de ${profile.displayName}',
            enabled: profile.active && !busy,
            onSelected: (action) => _selectAction(action, profile),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _ProfileAction.edit,
                child: Text('Editar perfil'),
              ),
              PopupMenuItem(
                value: _ProfileAction.groups,
                child: Text('Grupos vinculados'),
              ),
              PopupMenuItem(
                value: _ProfileAction.deactivate,
                child: Text('Desactivar perfil'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<DependentProfile>>(
    future: _profiles,
    builder: (context, snapshot) => WorkspacePage(
      title: 'Personas a mi cargo',
      wrapTitle: true,
      children: [
        const DependentIntro(
          icon: Icons.groups_outlined,
          description: 'Registra a familiares, amistades u otras personas sin cuenta propia para incluirlas en tus grupos.',
        ),
        FilledButton.icon(
          onPressed: busy ? null : _openForm,
          icon: const Icon(Icons.person_add_outlined),
          label: const Text('Agregar persona'),
        ),
        const SizedBox(height: 12),
        WorkspaceNotice(message: failure, busy: busy),
        if (snapshot.connectionState != ConnectionState.done)
          const WorkspaceNotice(busy: true)
        else if (snapshot.hasError)
          WorkspaceNotice(
            message: workspaceMessage(snapshot.error!),
            onRetry: _reload,
          )
        else ...[
          WorkspaceHeading('Personas registradas (${snapshot.data!.length})'),
          if (snapshot.data!.isEmpty)
            const WorkspaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Aún no has registrado personas.',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Agrega a una persona para vincular su perfil a un grupo.',
                  ),
                ],
              ),
            ),
          ...snapshot.data!.map(_card),
        ],
      ],
    ),
  );
}
