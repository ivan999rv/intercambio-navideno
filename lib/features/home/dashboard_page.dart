import 'package:material_ui/material_ui.dart';

import '../../app/app_config.dart';
import '../../shared/widgets/workspace_widgets.dart';
import '../auth/controllers/auth_controller.dart';
import '../exchanges/models/gift_exchange.dart';
import '../exchanges/widgets/exchange_card.dart';
import '../groups/models/family_group.dart';
import '../groups/repositories/workspace_repository.dart';
import '../groups/screens/group_details_page.dart';
import '../groups/screens/group_form_page.dart';
import '../invitations/screens/join_group_page.dart';
import 'profile_page.dart';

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
    final today = DateUtils.dateOnly(DateTime.now());
    final upcoming = await Future.wait(
      groups.map((group) async {
        final exchanges = await repository.listExchanges(group.id, from: today);
        return exchanges
            .where(
              (exchange) =>
                  exchange.status != ExchangeStatus.draft &&
                  exchange.status != ExchangeStatus.finished,
            )
            .map((exchange) => UpcomingExchange(group.name, exchange));
      }),
    );
    final ordered = upcoming.expand((items) => items).toList()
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
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Image.asset(
            AppConfig.logo,
            width: 160,
            semanticLabel: AppConfig.name,
          ),
          TextButton.icon(
            onPressed: () => _select(2),
            icon: const Icon(Icons.person_outline),
            label: const Text('Mi perfil'),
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

  List<Widget> _exchanges(List<UpcomingExchange> items) => [
    const WorkspaceHeading('Próximos intercambios'),
    if (items.isEmpty) const Text('Aún no tienes intercambios próximos.'),
    for (final item in _selected == 0 ? items.take(3) : items)
      ExchangeCard(exchange: item.exchange, groupName: item.groupName),
  ];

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
