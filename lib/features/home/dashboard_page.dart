import 'package:material_ui/material_ui.dart';

import '../../app/app_config.dart';
import '../../shared/widgets/workspace_widgets.dart';
import '../auth/controllers/auth_controller.dart';
import '../dependents/screens/family_section.dart';
import '../exchanges/models/gift_exchange.dart';
import '../exchanges/screens/exchange_details_page.dart';
import '../exchanges/widgets/exchange_card.dart';
import '../groups/models/family_group.dart';
import '../groups/repositories/workspace_repository.dart';
import '../groups/screens/group_details_page.dart';
import '../groups/screens/group_form_page.dart';
import '../invitations/screens/join_group_page.dart';
import 'profile_page.dart';

enum _DashboardAction { dependents, profile, signOut }

class DashboardPage extends StatefulWidget {
  const DashboardPage({required this.controller, this.repository, super.key});

  final AuthController controller;
  final WorkspaceRepository? repository;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  static const _labels = ['Inicio', 'Intercambios', 'Perfil'];
  static const _icons = [
    Icons.home_outlined,
    Icons.card_giftcard_outlined,
    Icons.person_outline,
  ];
  int _selected = 0;
  late Future<(List<FamilyGroup>, List<UpcomingExchange>)>? _data = _load();

  Future<(List<FamilyGroup>, List<UpcomingExchange>)>? _load() {
    final repository = widget.repository;
    final uid = widget.controller.user?.uid;
    if (repository == null || uid == null) return null;
    return _fetch(repository, uid);
  }

  Future<(List<FamilyGroup>, List<UpcomingExchange>)> _fetch(
    WorkspaceRepository repository,
    String uid,
  ) async {
    final groups = await repository.listGroups(uid);
    final exchangesByGroup = await Future.wait(
      groups.map((group) async {
        final exchanges = await repository.listExchanges(group.id);
        return exchanges.map(
          (exchange) => UpcomingExchange(group.id, group.name, exchange),
        );
      }),
    );
    final ordered = exchangesByGroup.expand((items) => items).toList()
      ..sort((a, b) => a.exchange.date.compareTo(b.exchange.date));
    return (groups, ordered);
  }

  void _refresh() {
    final next = _load();
    setState(() {
      _data = next;
    });
  }

  void _select(int index) => setState(() => _selected = index);

  Future<void> _openDependents() async {
    final workspace = widget.repository;
    final repository = workspace?.dependents;
    final uid = widget.controller.user?.uid;
    if (workspace == null || repository == null || uid == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DependentsPage(
          repository: repository,
          uid: uid,
          loadGroups: () => workspace.listGroups(uid),
        ),
      ),
    );
  }

  Future<void> _selectAction(_DashboardAction action) async {
    switch (action) {
      case _DashboardAction.dependents:
        await _openDependents();
      case _DashboardAction.profile:
        _select(2);
      case _DashboardAction.signOut:
        final controller = widget.controller;
        if (controller.busy) return;
        final signedOut = await controller.signOut();
        if (!signedOut && mounted && controller.message != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(controller.message!)));
        }
    }
  }

  Future<void> _openGroup(String id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GroupDetailsPage(
          repository: widget.repository!,
          groupId: id,
          user: widget.controller.user!,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _create() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => GroupFormPage(
          repository: widget.repository!,
          user: widget.controller.user!,
        ),
      ),
    );
    if (id != null && mounted) await _openGroup(id);
  }

  Future<void> _join() async {
    final user = widget.controller.user!;
    final accepted = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => JoinGroupPage(
          repository: widget.repository!,
          user: user,
          canRedeem: () =>
              widget.controller.stage == AuthStage.signedIn &&
              widget.controller.user?.uid == user.uid,
        ),
      ),
    );
    if (accepted != null && mounted) {
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ya formas parte del grupo.')),
      );
    }
  }

  List<Widget> _intro() {
    final name = widget.controller.user?.displayName?.trim();
    final theme = Theme.of(context);
    final canWrite = widget.repository != null;
    return [
      Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Image.asset(
                AppConfig.logo,
                width: 160,
                semanticLabel: AppConfig.name,
              ),
            ),
          ),
          WorkspaceMenu<_DashboardAction>(
            label: 'Menú principal',
            onSelected: _selectAction,
            itemBuilder: (_) => [
              if (widget.repository?.dependents != null)
                const PopupMenuItem(
                  value: _DashboardAction.dependents,
                  child: Text('Personas a mi cargo'),
                ),
              const PopupMenuItem(
                value: _DashboardAction.profile,
                child: Text('Mi perfil'),
              ),
              const PopupMenuItem(
                value: _DashboardAction.signOut,
                child: Text('Cerrar sesión'),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 12),
      WorkspaceCard(
        tint: const Color(0xFFFFF8EC),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.card_giftcard_outlined,
              color: theme.colorScheme.secondary,
            ),
            const SizedBox(height: 8),
            WorkspaceHeading(
              name == null || name.isEmpty ? '¡Hola!' : '¡Hola, $name!',
            ),
            const Text(AppConfig.tagline),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: canWrite ? _create : null,
                  icon: const Icon(Icons.add),
                  label: const Text('Crear grupo'),
                ),
                OutlinedButton(
                  onPressed: canWrite ? _join : null,
                  child: const Text('Unirme a un grupo'),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _groups(List<FamilyGroup> groups) => [
    const WorkspaceHeading('Mis grupos'),
    if (groups.isEmpty)
      const WorkspaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tu primera sorpresa te espera',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 6),
            Text('Crea un grupo o únete a tu familia'),
          ],
        ),
      ),
    for (final group in groups)
      WorkspaceCard(
        onTap: () => _openGroup(group.id),
        child: Row(
          children: [
            const Icon(Icons.groups_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (group.description.isNotEmpty)
                    Text(
                      group.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
  ];

  Future<void> _openExchange(UpcomingExchange item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExchangeDetailsPage(
          repository: widget.repository!,
          groupId: item.groupId,
          exchangeId: item.exchange.id,
          uid: widget.controller.user!.uid,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  List<Widget> _exchanges(List<UpcomingExchange> items) {
    final overview = _selected == 0;
    final today = GiftExchange.calendarDay(DateTime.now());
    final visible = overview
        ? items
              .where(
                (item) =>
                    !item.exchange.date.isBefore(today) &&
                    item.exchange.status != ExchangeStatus.draft &&
                    item.exchange.status != ExchangeStatus.finished &&
                    item.exchange.status != ExchangeStatus.canceled,
              )
              .take(3)
        : items;
    return [
      WorkspaceHeading(overview ? 'Próximos intercambios' : 'Intercambios'),
      if (visible.isEmpty)
        Text(
          overview
              ? 'Aún no tienes intercambios próximos.'
              : 'Aún no tienes intercambios.',
        ),
      for (final item in visible)
        ExchangeCard(
          exchange: item.exchange,
          groupName: item.groupName,
          onOpen: () => _openExchange(item),
        ),
    ];
  }

  Widget _selectedContent() {
    if (_selected == 2) {
      return ListenableBuilder(
        listenable: widget.controller,
        builder: (context, child) => ProfilePage(controller: widget.controller),
      );
    }

    return FutureBuilder<(List<FamilyGroup>, List<UpcomingExchange>)>(
      future: _data,
      builder: (context, snapshot) => WorkspaceContent(
        children: [
          if (_selected == 0) ..._intro(),
          if (_data == null)
            const WorkspaceNotice(
              message: 'Los grupos e intercambios están disponibles en el entorno local de pruebas.',
            )
          else if (snapshot.connectionState != ConnectionState.done)
            const WorkspaceNotice(busy: true)
          else if (snapshot.hasError)
            WorkspaceNotice(
              message: workspaceMessage(snapshot.error!),
              onRetry: _refresh,
            )
          else ...[
            if (_selected == 0) ..._groups(snapshot.data!.$1),
            ..._exchanges(snapshot.data!.$2),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('Actualizar'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 820;
      return Scaffold(
        body: Row(
          children: [
            if (wide)
              NavigationRail(
                selectedIndex: _selected,
                onDestinationSelected: _select,
                labelType: NavigationRailLabelType.all,
                minWidth: 128,
                scrollable: true,
                destinations: [
                  for (var i = 0; i < _labels.length; i++)
                    NavigationRailDestination(
                      icon: Icon(_icons[i]),
                      label: Text(_labels[i]),
                    ),
                ],
              ),
            Expanded(child: SafeArea(child: _selectedContent())),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: _selected,
                onDestinationSelected: _select,
                destinations: [
                  for (var i = 0; i < _labels.length; i++)
                    NavigationDestination(
                      icon: Icon(_icons[i]),
                      label: _labels[i],
                    ),
                ],
              ),
      );
    },
  );
}
