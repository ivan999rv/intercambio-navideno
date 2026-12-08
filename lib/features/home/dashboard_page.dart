import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/services/shared_subscription.dart';

import '../../app/app_config.dart';
import '../../app/theme/toco_theme.dart';
import '../../shared/widgets/toco_feedback.dart';
import '../../shared/widgets/workspace_widgets.dart';
import '../auth/controllers/auth_controller.dart';
import '../dependents/screens/family_section.dart';
import '../dependents/repositories/dependents_repository.dart';
import '../exchanges/models/gift_exchange.dart';
import '../exchanges/models/draw_result.dart';
import '../exchanges/screens/personal_draw_page.dart';
import '../exchanges/screens/exchange_details_page.dart';
import '../exchanges/widgets/exchange_card.dart';
import '../exchanges/widgets/secret_paper_access.dart';
import '../groups/models/family_group.dart';
import '../groups/repositories/workspace_repository.dart';
import '../groups/screens/group_details_page.dart';
import '../groups/screens/group_form_page.dart';
import '../inclusion/inclusion_pages.dart';
import '../inclusion/inclusion_repository.dart';
import '../invitations/screens/join_group_page.dart';
import '../notifications/android_push_controller.dart';
import '../notifications/notification_repository.dart';
import '../platform/group_creation_page.dart';
import '../platform/platform_repository.dart';
import '../platform/superadmin_page.dart';
import 'profile_page.dart';
import 'widgets/dashboard_widgets.dart';
import 'widgets/home_hero.dart';

enum _DashboardAction { dependents, profile, signOut }

class DashboardPage extends StatefulWidget {
  const DashboardPage({required this.controller, this.repository, super.key});

  final AuthController controller;
  final WorkspaceRepository? repository;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  NotificationRepository? get _notifications => switch (widget.repository) {
    final NotificationWorkspace repository => repository.notifications,
    _ => null,
  };

  AndroidPushController? get _androidPush => switch (widget.repository) {
    final PushWorkspace repository => repository.androidPush,
    _ => null,
  };

  PlatformRepository? get _platform => switch (widget.repository) {
    final PlatformWorkspace repository => repository.platform,
    _ => null,
  };

  static const _labels = ['Inicio', 'Intercambios', 'Perfil'];
  static const _icons = [
    Icons.home_outlined,
    Icons.card_giftcard_outlined,
    Icons.person_outline,
  ];
  static const _selectedIcons = [
    Icons.home_rounded,
    Icons.card_giftcard_rounded,
    Icons.person_rounded,
  ];
  int _selected = 0;
  StreamSubscription<Object?>? _dependentChanges;
  Timer? _midnight;
  late final _inbox = _sharedInbox();
  Stream<ExchangePage<UpcomingExchange>>? _history;
  int _historySize = exchangePageSize;
  final _roles = <String, Stream<GroupRole?>>{};
  final _paperLists = <(String, String), Future<List<DrawGiver>>>{};
  late Future<(List<FamilyGroup>, List<UpcomingExchange>)>? _data = _load();
  StreamSubscription<(List<FamilyGroup>, List<UpcomingExchange>)>?
  _subscription;
  AsyncSnapshot<(List<FamilyGroup>, List<UpcomingExchange>)> _liveSnapshot =
      const AsyncSnapshot.waiting();

  LiveWorkspaceRepository? get _live => switch (widget.repository) {
    final LiveWorkspaceRepository repository => repository,
    _ => null,
  };

  PagedExchangeWorkspace? get _paged => switch (widget.repository) {
    final PagedExchangeWorkspace repository => repository,
    _ => null,
  };

  Stream<NotificationInbox>? _sharedInbox() {
    final uid = widget.controller.user?.uid;
    final repository = widget.repository?.inclusion;
    if (uid == null || repository == null) return null;
    return shareLatest(() => repository.watchInbox(uid));
  }

  void _loadHistory() {
    final uid = widget.controller.user?.uid;
    if (uid != null) _history = _paged?.watchExchangeHistory(uid, _historySize);
  }

  @override
  void initState() {
    super.initState();
    _listen();
    _androidPush?.addListener(_checkPushOpen);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkPushOpen());
  }

  void _listen() {
    final uid = widget.controller.user?.uid;
    final live = _live;
    if (uid == null || live == null) return;
    _midnight?.cancel();
    if (_paged != null) {
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      _midnight = Timer(tomorrow.difference(now), _refresh);
    }
    _subscription = live
        .watchOverview(uid)
        .listen(
          (value) {
            if (!mounted) return;
            setState(() {
              final keys = {
                for (final item in value.$2)
                  if (item.exchange.status.isDrawn)
                    (item.groupId, item.exchange.id),
              };
              _paperLists.removeWhere((key, _) => !keys.contains(key));
              _liveSnapshot = AsyncSnapshot.withData(
                ConnectionState.active,
                value,
              );
            });
          },
          onError: (Object error, StackTrace stack) {
            if (mounted) {
              setState(
                () => _liveSnapshot = AsyncSnapshot.withError(
                  ConnectionState.active,
                  error,
                  stack,
                ),
              );
            }
          },
        );
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _androidPush?.removeListener(_checkPushOpen);
    unawaited(_subscription?.cancel());
    unawaited(_dependentChanges?.cancel());
    super.dispose();
  }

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
    if (_paged != null && _selected != 0) {
      if (_selected == 1) {
        setState(() {
          _paperLists.clear();
          _loadHistory();
        });
      }
      return;
    }
    if (_live != null) {
      unawaited(_subscription?.cancel());
      setState(_paperLists.clear);
      _listen();
      return;
    }
    final next = _load();
    setState(() {
      _roles.clear();
      _paperLists.clear();
      _data = next;
    });
  }

  void _select(int index) {
    if (_selected == index) return;
    unawaited(_dependentChanges?.cancel());
    _dependentChanges = null;
    setState(() {
      _selected = index;
      if (index == 1) _paperLists.clear();
    });
    if (_paged != null) {
      if (index == 0) {
        _listen();
      } else {
        _midnight?.cancel();
        unawaited(_subscription?.cancel());
        _subscription = null;
        if (index == 1) _loadHistory();
      }
    }
    final uid = widget.controller.user?.uid;
    final profiles = switch (widget.repository?.dependents) {
      final LiveDependentsRepository repository => repository,
      _ => null,
    };
    if (index == 1 && uid != null && profiles != null) {
      _dependentChanges = profiles.watchDependents(uid).skip(1).listen((_) {
        if (mounted) setState(_paperLists.clear);
      }, onError: (Object _) {});
    }
  }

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
          personalProfiles: workspace.personalProfiles,
          inclusion: workspace.inclusion,
        ),
      ),
    );
  }

  void _openRequests(String groupId, {String? requestId}) {
    final uid = widget.controller.user?.uid;
    final inclusion = widget.repository?.inclusion;
    if (uid == null || inclusion == null) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GroupRequestsPage(
          repository: inclusion,
          uid: uid,
          groupId: groupId,
          requestId: requestId,
          onOpenGroup: () => _openGroup(groupId),
        ),
      ),
    );
  }

  void _openNotifications() {
    final uid = widget.controller.user?.uid;
    final inclusion = widget.repository?.inclusion;
    if (uid == null || inclusion == null) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NotificationsPage(
          repository: inclusion,
          uid: uid,
          inbox: _inbox,
          onRequest: _openInboxItem,
          onPending: _openRequests,
          onGroup: _openNoticeGroup,
        ),
      ),
    );
  }

  bool _sameUser(String uid) =>
      mounted &&
      widget.controller.user?.uid == uid &&
      widget.controller.stage == AuthStage.signedIn;

  void _checkPushOpen() {
    if (!mounted) return;
    final uid = widget.controller.user?.uid;
    final id = uid == null ? null : _androidPush?.takeOpen(uid);
    if (id != null) unawaited(_openNotification(id, uid!, fromPush: true));
  }

  void _noticeUnavailable(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(workspaceMessage(error))));
  }

  Future<void> _openNoticeGroup(String groupId) async {
    final uid = widget.controller.user?.uid;
    if (uid == null) return;
    try {
      await widget.repository?.groupDetails(groupId, uid);
      if (_sameUser(uid)) await _openGroup(groupId);
    } catch (error) {
      if (_sameUser(uid)) _noticeUnavailable(error);
    }
  }

  Future<void> _openInboxItem(TocoNotification event) async {
    final uid = widget.controller.user?.uid;
    final inclusion = widget.repository?.inclusion;
    if (uid == null || inclusion == null) return;
    if (event.administrative && event.requestId != null) {
      try {
        final allowed = await inclusion
            .watchManager(event.groupId, uid)
            .first
            .timeout(const Duration(seconds: 12));
        if (!_sameUser(uid)) return;
        if (!allowed ||
            await inclusion
                    .watchRequest(event.groupId, event.requestId!)
                    .first
                    .timeout(const Duration(seconds: 12)) ==
                null) {
          throw const WorkspaceFailure('La solicitud ya no está disponible.');
        }
        if (_sameUser(uid)) {
          _openRequests(event.groupId, requestId: event.requestId);
        }
      } catch (error) {
        if (_sameUser(uid)) _noticeUnavailable(error);
      }
    } else if (_notifications != null) {
      await _openNotification(event.id, uid);
    } else {
      // Workspaces without a callable repository still use the Firestore-authorized screens.
      await _showNotification(
        NotificationDestination(
          type: event.type.name,
          groupId: event.groupId,
          exchangeId: event.exchangeId,
          requestId: event.requestId,
        ),
        event.id,
        uid,
      );
    }
  }

  Future<void> _openNotification(
    String id,
    String uid, {
    bool fromPush = false,
  }) async {
    final repository = _notifications;
    if (repository == null || !_sameUser(uid)) return;
    try {
      final location = await repository.open(id);
      if (!_sameUser(uid)) return;
      if (fromPush) {
        unawaited(
          widget.repository!.inclusion
              ?.markRead(uid, [id])
              .catchError((Object _) {}),
        );
      }
      await _showNotification(location, id, uid);
    } catch (error) {
      if (_sameUser(uid)) _noticeUnavailable(error);
    }
  }

  Future<void> _showNotification(
    NotificationDestination location,
    String id,
    String uid,
  ) async {
    final groupId = location.groupId;
    final exchangeId = location.exchangeId;
    if (location.type == NotificationType.creationRequested.name) {
      if (_platform case final platform?) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => SuperadminPage(
              repository: platform,
              uid: uid,
              openRequests: true,
            ),
          ),
        );
      }
    } else if (location.type == NotificationType.accountInvitation.name &&
        groupId != null) {
      final repository = _notifications;
      if (repository == null) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Invitación a un grupo'),
          content: Text(
            '¿Quieres unirte a ${location.groupName ?? 'este grupo'}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cerrar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Aceptar invitación'),
            ),
          ],
        ),
      );
      if (accepted == true && _sameUser(uid)) {
        final joined = await repository.acceptInvitation(id);
        if (_sameUser(uid)) await _openGroup(joined);
      }
    } else if (groupId != null && exchangeId != null) {
      if (location.giverId case final giverId?) {
        final repository = widget.repository?.drawResults;
        if (repository == null) return;
        final givers = await repository.myGifts(groupId, exchangeId);
        if (!mounted || !_sameUser(uid)) return;
        final giver = givers.where((giver) => giver.id == giverId).firstOrNull;
        if (giver == null) {
          throw const WorkspaceFailure('Este papelito ya no está disponible.');
        }
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => PersonalDrawPage(
              repository: repository,
              groupId: groupId,
              exchangeId: exchangeId,
              giver: giver,
              openFromNotification: true,
            ),
          ),
        );
      } else {
        await _openExchangeDetails(groupId, exchangeId);
      }
    } else if (groupId != null && location.requestId != null) {
      _openRequests(groupId, requestId: location.requestId);
    } else if (groupId != null && groupId.isNotEmpty) {
      await _openNoticeGroup(groupId);
    } else if (_platform case final platform?) {
      await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => GroupCreationPage(
            platform: platform,
            workspace: widget.repository!,
            user: widget.controller.user!,
          ),
        ),
      );
      if (_sameUser(uid) && _live == null) _refresh();
    }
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
    if (mounted && _live == null) _refresh();
  }

  Future<void> _create() async {
    final platform = _platform;
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => platform == null
            ? GroupFormPage(
                repository: widget.repository!,
                user: widget.controller.user!,
              )
            : GroupCreationPage(
                platform: platform,
                workspace: widget.repository!,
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

  Widget _header(double gutter) => DecoratedBox(
    decoration: const BoxDecoration(
      color: TocoPalette.white,
      border: Border(bottom: BorderSide(color: TocoPalette.border)),
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: gutter,
            vertical: TocoSpace.sm,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Image.asset(
                AppConfig.logo,
                width: 135,
                semanticLabel: AppConfig.name,
              ),
              const Spacer(),
              if (widget.repository?.inclusion case final inbox?)
                if (widget.controller.user?.uid case final uid?)
                  NotificationBell(
                    key: ValueKey(uid),
                    repository: inbox,
                    uid: uid,
                    inbox: _inbox,
                    onPressed: _openNotifications,
                  ),
              WorkspaceMenu<_DashboardAction>(
                label: 'Menú principal',
                onSelected: _selectAction,
                itemBuilder: (_) => [
                  if (widget.repository?.dependents != null)
                    const PopupMenuItem(
                      value: _DashboardAction.dependents,
                      child: _DashboardMenuItem(
                        Icons.family_restroom_outlined,
                        'Personas a mi cargo',
                      ),
                    ),
                  const PopupMenuItem(
                    value: _DashboardAction.profile,
                    child: _DashboardMenuItem(
                      Icons.person_outline,
                      'Mi perfil',
                    ),
                  ),
                  const PopupMenuDivider(height: TocoSpace.md),
                  const PopupMenuItem(
                    value: _DashboardAction.signOut,
                    child: _DashboardMenuItem(
                      Icons.logout,
                      'Cerrar sesión',
                      color: TocoPalette.error,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Stream<GroupRole?> _groupRole(String id) => _roles.putIfAbsent(id, () {
    final uid = widget.controller.user?.uid;
    final repository = widget.repository;
    if (uid == null || repository == null) return Stream.value(null);
    return Stream<GroupRole?>.multi((sink) {
      final subscription = repository
          .watchGroupAccess(id, uid)
          .listen((access) => sink.add(access?.role), onError: sink.addError);
      sink.onCancel = subscription.cancel;
    });
  });

  Widget _groupHeading(int count) => _DashboardSectionTitle(
    'Mis grupos',
    trailing: Padding(
      padding: const EdgeInsets.only(top: TocoSpace.md),
      child: Semantics(
        label: count == 1 ? '1 grupo' : '$count grupos',
        excludeSemantics: true,
        child: TocoStatusBadge('$count'),
      ),
    ),
  );

  Widget _groups(List<FamilyGroup> groups) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (groups.isEmpty)
        const TocoEmptyState(
          icon: Icons.groups_outlined,
          title: 'Tu primera sorpresa te espera',
          message: 'Crea un grupo o únete a tu familia.',
        ),
      for (final group in groups)
        HomeGroupCard(
          key: ValueKey(group.id),
          group: group,
          role: _groupRole(group.id),
          onOpen: () => _openGroup(group.id),
        ),
    ],
  );

  Future<void> _openExchange(UpcomingExchange item) =>
      _openExchangeDetails(item.groupId, item.exchange.id);

  Future<void> _openExchangeDetails(String groupId, String exchangeId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExchangeDetailsPage(
          repository: widget.repository!,
          groupId: groupId,
          exchangeId: exchangeId,
          uid: widget.controller.user!.uid,
        ),
      ),
    );
    if (mounted && _live == null) _refresh();
  }

  Widget _refreshButton() => TextButton.icon(
    onPressed: _refresh,
    icon: const Icon(Icons.refresh_rounded, size: 18),
    label: const Text('Actualizar'),
  );

  Widget _upcomingHeading() => _DashboardSectionTitle(
    'Próximos intercambios',
    trailing: IconButton(
      tooltip: 'Actualizar grupos e intercambios',
      onPressed: _refresh,
      icon: const Icon(Icons.refresh_rounded, size: 22),
      color: TocoPalette.cherry,
    ),
  );

  Widget _upcoming(List<UpcomingExchange> items, DateTime today) {
    final visible = items
        .where(
          (item) =>
              !item.exchange.date.isBefore(today) &&
              item.exchange.status != ExchangeStatus.deleting &&
              item.exchange.status != ExchangeStatus.canceled,
        )
        .take(3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (visible.isEmpty)
          const TocoEmptyState(
            icon: Icons.card_giftcard_outlined,
            title: 'Las sorpresas están por llegar.',
            message: 'Aquí aparecerán tus próximos intercambios.',
          ),
        for (final item in visible)
          HomeExchangeCard(
            item: item,
            today: today,
            onOpen: () => _openExchange(item),
          ),
      ],
    );
  }

  Widget _dashboardData(
    (List<FamilyGroup>, List<UpcomingExchange>) data,
    DateTime today,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final groupHeading = _groupHeading(data.$1.length);
      final exchangeHeading = _upcomingHeading();
      final groups = _groups(data.$1);
      final exchanges = _upcoming(data.$2, today);
      if (HomeColumns.fit(context, constraints.maxWidth)) {
        return Column(
          children: [
            HomeColumns(
              left: groupHeading,
              right: exchangeHeading,
              matchHeight: true,
            ),
            HomeColumns(left: groups, right: exchanges),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          groupHeading,
          groups,
          const SizedBox(height: TocoSpace.lg),
          exchangeHeading,
          exchanges,
        ],
      );
    },
  );

  Widget? _dataNotice(
    AsyncSnapshot<(List<FamilyGroup>, List<UpcomingExchange>)> snapshot,
  ) {
    if (_live == null && _data == null) {
      return const WorkspaceNotice(
        message: 'Los grupos e intercambios están disponibles en el entorno local de pruebas.',
      );
    }
    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return const WorkspaceNotice(busy: true);
    }
    if (snapshot.hasError) {
      return WorkspaceNotice(
        message: workspaceMessage(snapshot.error!),
        onRetry: _refresh,
      );
    }
    return null;
  }

  Widget _overview(
    AsyncSnapshot<(List<FamilyGroup>, List<UpcomingExchange>)> snapshot,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final gutter = constraints.maxWidth >= 700
          ? TocoSpace.xxl
          : TocoSpace.lg + TocoSpace.xs;
      final today = GiftExchange.calendarDay(DateTime.now());
      final notice = _dataNotice(snapshot);
      return Column(
        children: [
          _header(gutter),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: ListView(
                  key: const PageStorageKey('dashboard-overview'),
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    TocoSpace.xl,
                    gutter,
                    TocoSpace.xxl,
                  ),
                  children: [
                    HomeGreeting(
                      name: widget.controller.user?.displayName?.trim(),
                      today: today,
                    ),
                    const SizedBox(height: TocoSpace.xl),
                    const HomeHero(),
                    const SizedBox(height: TocoSpace.lg),
                    HomeQuickActions(
                      onCreate: widget.repository == null ? null : _create,
                      onJoin: widget.repository == null ? null : _join,
                    ),
                    const SizedBox(height: TocoSpace.lg),
                    if (notice != null)
                      notice
                    else
                      _dashboardData(snapshot.data!, today),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _exchangeList(
    AsyncSnapshot<(List<FamilyGroup>, List<UpcomingExchange>)> snapshot, {
    bool hasMore = false,
  }) {
    final notice = _dataNotice(snapshot);
    return WorkspaceContent(
      children: [
        if (notice != null)
          notice
        else ...[
          const WorkspaceHeading('Mis intercambios'),
          if (snapshot.data!.$2.isEmpty)
            const TocoEmptyState(
              icon: Icons.card_giftcard_outlined,
              title: 'Aún no tienes intercambios.',
              message:
                  'Los intercambios aparecen cuando se crean en tus grupos.',
            ),
          for (final item in snapshot.data!.$2) _exchangeEntry(item),
          if (hasMore)
            OutlinedButton(
              onPressed: () => setState(() {
                _historySize += exchangePageSize;
                _loadHistory();
              }),
              child: const Text('Cargar más intercambios'),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _refreshButton(),
          ),
        ],
      ],
    );
  }

  Widget _exchangeEntry(UpcomingExchange item) {
    Widget card([Widget? papers]) => ExchangeCard(
      key: ValueKey((item.groupId, item.exchange.id)),
      exchange: item.exchange,
      groupName: item.groupName,
      onOpen: () => _openExchange(item),
      paperAccess: papers,
    );
    final repository = widget.repository?.drawResults;
    if (!item.exchange.status.isDrawn || repository == null) return card();
    final future = _paperLists.putIfAbsent((
      item.groupId,
      item.exchange.id,
    ), () => repository.myGifts(item.groupId, item.exchange.id));
    return FutureBuilder<List<DrawGiver>>(
      key: ValueKey((item.groupId, item.exchange.id)),
      future: future,
      builder: (context, snapshot) {
        final givers = snapshot.data;
        if (givers == null || givers.isEmpty) return card();
        return card(
          SecretPaperAccess(
            givers: givers,
            onOpen: (giver) => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => PersonalDrawPage(
                  repository: repository,
                  groupId: item.groupId,
                  exchangeId: item.exchange.id,
                  exchangeName: item.exchange.name,
                  giver: giver,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _selectedContent() {
    if (_selected == 2) {
      return ListenableBuilder(
        listenable: widget.controller,
        builder: (context, child) => ProfilePage(
          controller: widget.controller,
          repository: widget.repository?.personalProfiles,
          platform: _platform,
          androidPush: _androidPush,
        ),
      );
    }

    if (_selected == 1 && _paged != null) {
      return StreamBuilder<ExchangePage<UpcomingExchange>>(
        stream: _history,
        builder: (_, snapshot) => _exchangeList(
          snapshot.hasError
              ? AsyncSnapshot.withError(
                  snapshot.connectionState,
                  snapshot.error!,
                )
              : snapshot.hasData
              ? AsyncSnapshot.withData(snapshot.connectionState, (
                  const [],
                  snapshot.data!.items,
                ))
              : const AsyncSnapshot.waiting(),
          hasMore:
              snapshot.connectionState == ConnectionState.active &&
              (snapshot.data?.hasMore ?? false),
        ),
      );
    }

    if (_live != null) {
      return _selected == 0
          ? _overview(_liveSnapshot)
          : _exchangeList(_liveSnapshot);
    }
    return FutureBuilder<(List<FamilyGroup>, List<UpcomingExchange>)>(
      future: _data,
      builder: (context, snapshot) =>
          _selected == 0 ? _overview(snapshot) : _exchangeList(snapshot),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 820;
      return Scaffold(
        backgroundColor: TocoPalette.ivory,
        body: Row(
          children: [
            if (wide) ...[
              ColoredBox(
                color: TocoPalette.white,
                child: SafeArea(
                  right: false,
                  child: NavigationRail(
                    selectedIndex: _selected,
                    onDestinationSelected: _select,
                    labelType: NavigationRailLabelType.all,
                    minWidth: 128,
                    groupAlignment: -0.9,
                    scrollable: true,
                    destinations: [
                      for (var i = 0; i < _labels.length; i++)
                        NavigationRailDestination(
                          icon: Icon(_icons[i]),
                          selectedIcon: Icon(_selectedIcons[i]),
                          label: Text(_labels[i]),
                        ),
                    ],
                  ),
                ),
              ),
              const VerticalDivider(width: 1),
            ],
            Expanded(
              child: SafeArea(
                left: !wide,
                bottom: wide,
                child: _selectedContent(),
              ),
            ),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Divider(height: 1),
                  NavigationBar(
                    animationDuration: TocoMotion.durationOf(context),
                    selectedIndex: _selected,
                    onDestinationSelected: _select,
                    destinations: [
                      for (var i = 0; i < _labels.length; i++)
                        NavigationDestination(
                          icon: Icon(_icons[i]),
                          selectedIcon: Icon(_selectedIcons[i]),
                          label: _labels[i],
                        ),
                    ],
                  ),
                ],
              ),
      );
    },
  );
}

class _DashboardSectionTitle extends StatelessWidget {
  const _DashboardSectionTitle(this.title, {required this.trailing});

  final String title;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: TocoSpace.sm),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(top: TocoSpace.sm),
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
            ),
          ),
          const SizedBox(width: TocoSpace.xs),
          trailing,
        ],
      ),
    ),
  );
}

class _DashboardMenuItem extends StatelessWidget {
  const _DashboardMenuItem(
    this.icon,
    this.label, {
    this.color = TocoPalette.ink,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: color, size: 20),
      const SizedBox(width: TocoSpace.md),
      Expanded(
        child: Text(label, style: TextStyle(color: color)),
      ),
    ],
  );
}
