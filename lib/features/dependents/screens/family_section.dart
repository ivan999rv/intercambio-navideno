import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../../inclusion/inclusion_repository.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/personal_profiles_repository.dart';
import '../../profiles/profile_avatar_badge.dart';
import '../../profiles/profile_sections.dart';
import '../models/dependent_profile.dart';
import '../repositories/dependents_repository.dart';
import 'dependent_form_page.dart';
import 'dependent_groups_page.dart';

enum _ProfileAction { preferences, groups, deactivate }

class DependentsPage extends StatefulWidget {
  const DependentsPage({
    required this.repository,
    required this.uid,
    required this.loadGroups,
    this.personalProfiles,
    this.inclusion,
    this.initialGroupId,
    super.key,
  });

  final DependentsRepository repository;
  final String uid;
  final Future<List<FamilyGroup>> Function() loadGroups;
  final PersonalProfilesRepository? personalProfiles;
  final InclusionRepository? inclusion;
  final String? initialGroupId;

  @override
  State<DependentsPage> createState() => _DependentsPageState();
}

class _DependentsPageState extends State<DependentsPage>
    with WorkspaceAction<DependentsPage> {
  late Future<List<DependentProfile>> _profiles = _load();
  late final _groups = widget.loadGroups();
  bool _confirmingDeactivation = false;
  final _appearance = <String, Future<PersonalDetails?>>{};

  Future<List<DependentProfile>> _load() =>
      widget.repository.listDependents(widget.uid);

  void _reload() {
    final next = _load();
    setState(() {
      _profiles = next;
      _appearance.clear();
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

  void _openGroups(DependentProfile profile, {bool showHistory = false}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DependentGroupsPage(
          repository: widget.repository,
          uid: widget.uid,
          profile: profile,
          loadGroups: widget.loadGroups,
          inclusion: widget.inclusion,
          initialGroupId: widget.initialGroupId,
          showHistory: showHistory,
        ),
      ),
    );
  }

  Future<void> _openPreferences(DependentProfile profile) async {
    final store = widget.personalProfiles;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => WorkspacePage(
          title: 'Perfil personal',
          wrapTitle: true,
          children: [
            WorkspaceHeading(profile.displayName),
            ProfileSections(
              repository: store,
              uid: widget.uid,
              name: profile.displayName,
              dependentId: profile.id,
              dependentAge: profile.age,
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() => _appearance.remove(profile.id));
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
              style: FilledButton.styleFrom(backgroundColor: TocoPalette.error),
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
      case _ProfileAction.preferences:
        _openPreferences(profile);
      case _ProfileAction.groups:
        _openGroups(profile);
      case _ProfileAction.deactivate:
        _deactivate(profile);
    }
  }

  Widget _profileControls(DependentProfile profile) {
    final editLabel = 'Editar perfil de ${profile.displayName}';
    final controls = [
      Semantics(
        label: editLabel,
        child: IconButton(
          tooltip: editLabel,
          onPressed: busy ? null : () => _openForm(profile),
          style: IconButton.styleFrom(
            backgroundColor: TocoPalette.cherrySoft,
            foregroundColor: TocoPalette.cherry,
            minimumSize: const Size.square(48),
          ),
          icon: const Icon(Icons.edit_outlined, size: 20),
        ),
      ),
      WorkspaceMenu<_ProfileAction>(
        label: 'Acciones de ${profile.displayName}',
        enabled: !busy,
        onSelected: (action) => _selectAction(action, profile),
        itemBuilder: (_) => [
          if (widget.inclusion == null) ...[
            if (widget.personalProfiles != null)
              const PopupMenuItem(
                value: _ProfileAction.preferences,
                child: Text('Gustos y privacidad'),
              ),
            const PopupMenuItem(
              value: _ProfileAction.groups,
              child: Text('Grupos vinculados'),
            ),
            const PopupMenuDivider(),
          ],
          const PopupMenuItem(
            value: _ProfileAction.deactivate,
            child: Text(
              'Desactivar perfil',
              style: TextStyle(color: TocoPalette.error),
            ),
          ),
        ],
      ),
    ];
    final width = MediaQuery.sizeOf(context).width;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    if (width <= 360 || (width < 480 && largeText)) {
      return Column(mainAxisSize: MainAxisSize.min, children: controls);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: controls);
  }

  Widget _card(DependentProfile profile) {
    final inclusion = widget.inclusion;
    final avatar = FutureBuilder(
      future: _appearance.putIfAbsent(
        profile.id,
        () async =>
            widget.personalProfiles?.load(widget.uid, dependentId: profile.id),
      ),
      builder: (context, snapshot) => ProfileAvatarBadge(
        name: profile.displayName,
        size: 48,
        avatar: snapshot.data?.avatar ?? ProfileAvatar.cherry,
      ),
    );
    return WorkspaceCard(
      key: ValueKey(profile.id),
      onTap: profile.active && !busy && widget.personalProfiles != null
          ? () => _openPreferences(profile)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TocoItemHeading(
            leading: avatar,
            title: profile.displayName,
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (profile.age case final age?)
                  Text(age == 1 ? '1 año' : '$age años'),
                const SizedBox(height: TocoSpace.xs),
                TocoStatusBadge(
                  profile.active ? 'Perfil activo' : 'Perfil desactivado',
                  color: profile.active
                      ? TocoPalette.success
                      : TocoPalette.muted,
                  background: profile.active
                      ? TocoPalette.successSoft
                      : TocoPalette.ivory,
                ),
              ],
            ),
            trailing: profile.active ? _profileControls(profile) : null,
          ),
          if (inclusion != null && profile.active) ...[
            const SizedBox(height: TocoSpace.md),
            const Divider(height: 1),
            const SizedBox(height: TocoSpace.sm),
            FutureBuilder<List<FamilyGroup>>(
              future: _groups,
              builder: (context, snapshot) => _DependentMemberships(
                key: ValueKey((profile.id, snapshot.data)),
                inclusion: inclusion,
                uid: widget.uid,
                person: profile.id,
                groups: snapshot.data ?? const [],
                loading: snapshot.connectionState != ConnectionState.done,
                error: snapshot.hasError,
              ),
            ),
            const SizedBox(height: TocoSpace.md),
            TocoActionGrid(
              minColumnWidth: 114,
              maxColumns: widget.personalProfiles == null ? 1 : 2,
              children: [
                if (widget.personalProfiles != null)
                  TocoActionButton(
                    icon: Icons.favorite_border,
                    label: 'Gustos y privacidad',
                    soft: true,
                    onPressed: busy ? null : () => _openPreferences(profile),
                  ),
                TocoActionButton(
                  icon: Icons.link,
                  soft: true,
                  label: widget.initialGroupId == null
                      ? 'Vincular a un grupo'
                      : 'Vincular persona',
                  onPressed: busy ? null : () => _openGroups(profile),
                ),
              ],
            ),
          ],
          if (inclusion != null) ...[
            const SizedBox(height: TocoSpace.sm),
            const Divider(height: 1),
            TocoNavigationRow(
              icon: Icons.inbox_outlined,
              label: 'Consultar solicitudes',
              onTap: busy
                  ? null
                  : () => _openGroups(profile, showHistory: true),
            ),
          ],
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
        WorkspaceCard(
          tint: TocoPalette.ivory,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TocoItemHeading(
                leading: TocoIconBadge(icon: Icons.family_restroom_outlined),
                title: 'Perfiles que administras',
                subtitle: Text(
                  'Agrega a las personas sin cuenta propia que quieras incluir en tus grupos.',
                ),
              ),
              const SizedBox(height: TocoSpace.md),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TocoActionButton(
                  icon: Icons.person_add_outlined,
                  label: 'Agregar persona',
                  primary: true,
                  onPressed: busy ? null : _openForm,
                ),
              ),
            ],
          ),
        ),
        WorkspaceNotice(message: failure, busy: busy),
        if (snapshot.connectionState != ConnectionState.done)
          const WorkspaceNotice(busy: true)
        else if (snapshot.hasError)
          WorkspaceNotice(
            message: workspaceMessage(snapshot.error!),
            onRetry: _reload,
          )
        else ...[
          TocoSectionTitle(
            'Personas registradas',
            count: snapshot.data!.length,
          ),
          if (snapshot.data!.isEmpty)
            const TocoEmptyState(
              icon: Icons.person_add_outlined,
              title: 'Aún no has registrado personas.',
              message:
                  'Agrega a una persona para vincular su perfil a un grupo.',
            ),
          ...snapshot.data!.map(_card),
        ],
      ],
    ),
  );
}

class _DependentMemberships extends StatefulWidget {
  const _DependentMemberships({
    required this.inclusion,
    required this.uid,
    required this.person,
    required this.groups,
    required this.loading,
    required this.error,
    super.key,
  });

  final InclusionRepository inclusion;
  final String uid, person;
  final List<FamilyGroup> groups;
  final bool loading, error;

  @override
  State<_DependentMemberships> createState() => _DependentMembershipsState();
}

class _DependentMembershipsState extends State<_DependentMemberships> {
  final _listeners = <StreamSubscription<dynamic>>[];
  final _links = <String, bool>{};
  final _pending = <String, bool>{};
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    for (final group in widget.groups) {
      final repo = widget.inclusion;
      _listeners.add(
        repo
            .watchLinked(group.id, widget.uid, widget.person)
            .listen(
              (linked) => setState(() => _links[group.id] = linked),
              onError: _error,
            ),
      );
      _listeners.add(
        repo
            .watchMine(group.id, widget.uid, widget.person)
            .listen(
              (requests) => setState(
                () => _pending[group.id] =
                    requests.firstOrNull?.status == InclusionStatus.pending,
              ),
              onError: _error,
            ),
      );
    }
  }

  void _error(Object error) {
    if (mounted) setState(() => _failed = true);
  }

  @override
  void dispose() {
    for (final listener in _listeners) {
      unawaited(listener.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed || widget.error) {
      return const TocoMetaLine(
        Icons.sync_problem_outlined,
        'Resumen del grupo no disponible',
      );
    }
    if (widget.loading ||
        _links.length < widget.groups.length ||
        _pending.length < widget.groups.length) {
      return const TocoMetaLine(
        Icons.schedule_outlined,
        'Consultando vínculos y solicitudes…',
      );
    }
    final linked = widget.groups
        .where((group) => _links[group.id] == true)
        .toList();
    final pending = widget.groups
        .where(
          (group) => _links[group.id] != true && _pending[group.id] == true,
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TocoMetaLine(
          Icons.link,
          linked.isEmpty
              ? '0 grupos vinculados'
              : '${linked.length == 1 ? '1 grupo vinculado' : '${linked.length} grupos vinculados'} · ${_names(linked)}',
        ),
        if (pending.isNotEmpty)
          TocoMetaLine(
            Icons.schedule_outlined,
            'Pendiente de autorización: ${_names(pending)}',
          ),
      ],
    );
  }

  String _names(List<FamilyGroup> groups) =>
      '${groups.take(2).map((group) => group.name).join(', ')}${groups.length > 2 ? ' y ${groups.length - 2} más' : ''}';
}
