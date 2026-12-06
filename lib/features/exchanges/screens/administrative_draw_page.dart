import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../models/draw_result.dart';
import '../repositories/draw_results_repository.dart';

class AdministrativeDrawPage extends StatefulWidget {
  const AdministrativeDrawPage({
    required this.repository,
    required this.access,
    required this.groupId,
    required this.exchangeId,
    super.key,
  });

  final DrawResultsRepository repository;
  final Stream<GroupAccess?> access;
  final String groupId;
  final String exchangeId;

  @override
  State<AdministrativeDrawPage> createState() => _AdministrativeDrawPageState();
}

class _AdministrativeDrawPageState extends State<AdministrativeDrawPage> {
  late final AppLifecycleListener _lifecycle;
  late StreamSubscription<GroupAccess?> _access;
  GroupAccess? _permission;
  List<DrawGiver>? _givers;
  RevealedAssignment? _result;
  String? _selected, _failure;
  int _request = 0;
  bool _checking = false;
  bool _known = false;

  @override
  void initState() {
    super.initState();
    _watchAccess();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) {
          setState(_hide);
        } else {
          _loadIfVisible();
        }
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) {
      _hide();
    } else {
      _loadIfVisible();
    }
  }

  @override
  void didUpdateWidget(AdministrativeDrawPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exchangeId == widget.exchangeId &&
        oldWidget.groupId == widget.groupId &&
        oldWidget.access == widget.access) {
      return;
    }
    _lock();
    _permission = null;
    _known = false;
    unawaited(_access.cancel());
    _watchAccess();
  }

  bool get _allowed => _permission?.canRevealDraw == true;

  void _watchAccess() {
    void update(GroupAccess? granted) {
      if (!mounted) return;
      setState(() {
        _permission = granted;
        _known = true;
        if (!_allowed) _lock();
      });
      if (_allowed) _loadIfVisible();
    }

    _access = widget.access.listen(update, onError: (Object _) => update(null));
  }

  void _hide() {
    _request++;
    _selected = null;
    _result = null;
    _checking = false;
  }

  void _lock() {
    _hide();
    _givers = null;
    _failure = null;
  }

  void _loadIfVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _current(_request) &&
          _givers == null &&
          _failure == null) {
        _load();
      }
    });
  }

  bool _current(int ticket) =>
      mounted &&
      _allowed &&
      _request == ticket &&
      ModalRoute.isCurrentOf(context) == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<void> _load() async {
    if (_checking || !_allowed) return;
    final ticket = ++_request;
    setState(() {
      _checking = true;
      _failure = null;
    });
    try {
      final givers = await widget.repository.givers(
        widget.groupId,
        widget.exchangeId,
      );
      if (_current(ticket)) setState(() => _givers = givers);
    } catch (error) {
      if (_current(ticket)) setState(() => _failure = workspaceMessage(error));
    } finally {
      if (mounted && ticket == _request) setState(() => _checking = false);
    }
  }

  Future<void> _reveal(DrawGiver giver) async {
    if (!_allowed || _givers == null) return;
    final ticket = ++_request;
    final hide = _selected == giver.id;
    setState(() {
      _selected = hide ? null : giver.id;
      _result = null;
      _failure = null;
    });
    if (hide) return;
    try {
      final result = await widget.repository.reveal(
        widget.groupId,
        widget.exchangeId,
        giverId: giver.id,
      );
      if (!_current(ticket) || _selected != result.giverId) return;
      setState(() => _result = result);
    } catch (error) {
      if (!_current(ticket)) return;
      setState(() {
        _lock();
        _failure = workspaceMessage(error);
      });
    }
  }

  @override
  void dispose() {
    _lock();
    _lifecycle.dispose();
    unawaited(_access.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) setState(_lock);
    },
    child: WorkspacePage(
      title: '¿Quién le dará a quién?',
      wrapTitle: true,
      maxWidth: 670,
      children: [
        const WorkspaceCard(
          tint: TocoPalette.ivory,
          child: TocoItemHeading(
            leading: TocoIconBadge(icon: Icons.lock_outline),
            title: 'Información confidencial',
            subtitle: Text(
              'Revisa que nadie más esté mirando. Puedes consultar una asignación a la vez.',
            ),
          ),
        ),
        WorkspaceNotice(
          message: _failure,
          busy: !_known || _checking,
          onRetry: _allowed && _failure != null ? _load : null,
        ),
        if (_known && !_allowed)
          const WorkspaceNotice(
            message:
                'Tu cuenta no tiene permiso para consultar estas asignaciones.',
          ),
        if (_givers case final givers?)
          for (final giver in givers)
            WorkspaceCard(
              key: ValueKey(giver.id),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          giver.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: TocoSpace.xs),
                        if (_result?.giverId == giver.id)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              'Le regala a ${_result!.recipientName}',
                            ),
                          )
                        else if (_selected == giver.id)
                          const Text('Consultando…')
                        else
                          Semantics(
                            label: 'Destinatario oculto',
                            excludeSemantics: true,
                            child: const Text('••••••••'),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: _selected == giver.id
                        ? 'Ocultar resultado de ${giver.name}'
                        : 'Revelar resultado de ${giver.name}',
                    onPressed: () => _reveal(giver),
                    icon: Icon(
                      _selected == giver.id
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ],
              ),
            ),
      ],
    ),
  );
}
