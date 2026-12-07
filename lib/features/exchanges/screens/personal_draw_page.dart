import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/profile_avatar_badge.dart';
import '../models/draw_result.dart';
import '../models/exchange_budget.dart';
import '../repositories/draw_results_repository.dart';
import '../widgets/folded_paper_painter.dart';
import '../widgets/shared_gift_preferences.dart';

class PersonalDrawPage extends StatefulWidget {
  const PersonalDrawPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    required this.giver,
    this.exchangeName,
    this.openFromNotification = false,
    super.key,
  });

  final DrawResultsRepository repository;
  final String groupId;
  final String exchangeId;
  final DrawGiver giver;
  final String? exchangeName;
  final bool openFromNotification;

  @override
  State<PersonalDrawPage> createState() => _PersonalDrawPageState();
}

enum _PaperStep { closed, unfolding, revealed }

class _PersonalDrawPageState extends State<PersonalDrawPage>
    with SingleTickerProviderStateMixin, WorkspaceAction<PersonalDrawPage> {
  late final AnimationController _motion = AnimationController(vsync: this);
  late final AppLifecycleListener _lifecycle;
  _PaperStep _step = _PaperStep.closed;
  PersonalDrawResult? _result;
  bool _showingPreferences = false;
  int _generation = 0;
  final _paperFocus = FocusNode(debugLabel: 'Abrir mi papelito');
  final _preferencesFocus = FocusNode(debugLabel: 'Ver sus gustos');

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _conceal();
      },
    );
    if (widget.openFromNotification) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context) == true) {
          _reveal(animate: false);
        }
      });
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _motion.dispose();
    _paperFocus.dispose();
    _preferencesFocus.dispose();
    _result = null;
    super.dispose();
  }

  void _clearResult() {
    _generation++;
    _motion.stop();
    _step = _PaperStep.closed;
    _result = null;
    _showingPreferences = false;
    failure = null;
  }

  void _conceal() => setState(_clearResult);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false &&
        _step != _PaperStep.closed) {
      _clearResult();
    }
  }

  @override
  void didUpdateWidget(PersonalDrawPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId != widget.groupId ||
        oldWidget.exchangeId != widget.exchangeId ||
        oldWidget.giver.id != widget.giver.id ||
        oldWidget.repository != widget.repository) {
      _conceal();
    }
  }

  bool _current(int ticket) =>
      mounted &&
      ticket == _generation &&
      ModalRoute.of(context)?.isCurrent == true;

  bool get _keyboard =>
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  void _focusAfterFrame(FocusNode node, _PaperStep step, int ticket) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current(ticket) && _step == step) node.requestFocus();
    });
  }

  void _hideResult() {
    final restoreFocus = _keyboard;
    _conceal();
    if (restoreFocus) {
      _focusAfterFrame(_paperFocus, _PaperStep.closed, _generation);
    }
  }

  Future<bool> _play(Duration duration) async {
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
      return true;
    }
    try {
      _motion.duration = duration;
      await _motion.forward(from: 0).orCancel;
      return true;
    } on TickerCanceled {
      return false;
    }
  }

  Future<PersonalDrawResult> _read() => widget.repository.personalResult(
    widget.groupId,
    widget.exchangeId,
    widget.giver.id,
    includeProfile: true,
  );

  Future<void> _reveal({bool animate = true}) async {
    if (_step != _PaperStep.closed || busy) return;
    final ticket = _generation;
    final restoreFocus = _paperFocus.hasFocus || _keyboard;
    setState(() => _step = _PaperStep.unfolding);
    await act(() async {
      final (result, finished) = await (
        _read(),
        animate ? _play(const Duration(milliseconds: 740)) : Future.value(true),
      ).wait;
      if (!finished || !_current(ticket)) return;
      setState(() {
        _result = result;
        _step = _PaperStep.revealed;
      });
    });
    if (_current(ticket) && _step == _PaperStep.unfolding) {
      setState(() => _step = _PaperStep.closed);
    }
    if (_current(ticket) && restoreFocus) {
      final focus = _step == _PaperStep.revealed
          ? _preferencesFocus
          : _paperFocus;
      _focusAfterFrame(focus, _step, ticket);
    }
  }

  Future<void> _preferences() async {
    if (busy || _result == null) return;
    if (_showingPreferences) {
      setState(() => _showingPreferences = false);
      return;
    }
    final ticket = _generation;
    final restoreFocus = _preferencesFocus.hasFocus || _keyboard;
    try {
      await act(() async {
        final refreshed = await _read();
        if (!_current(ticket)) return;
        setState(() {
          _result = refreshed;
          _showingPreferences = true;
        });
      });
    } finally {
      if (_current(ticket) && failure != null) {
        final message = failure;
        _conceal();
        setState(() => failure = message);
        if (restoreFocus) {
          _focusAfterFrame(_paperFocus, _PaperStep.closed, _generation);
        }
      } else if (_current(ticket) && restoreFocus) {
        _focusAfterFrame(_preferencesFocus, _PaperStep.revealed, ticket);
      }
    }
  }

  Widget _unopened() => WorkspaceCard(
    tint: TocoPalette.cherry,
    child: Column(
      children: [
        const SizedBox(height: TocoSpace.sm),
        Text(
          'Tu papelito secreto',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: TocoPalette.white),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: TocoSpace.lg),
        ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 252),
            child: AspectRatio(
              aspectRatio: 1.5,
              child: AnimatedBuilder(
                animation: _motion,
                builder: (_, _) => CustomPaint(
                  painter: FoldedPaperPainter(
                    _step == _PaperStep.unfolding ? _motion.value : 0,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: TocoSpace.lg),
        FilledButton.icon(
          focusNode: _paperFocus,
          style: FilledButton.styleFrom(
            backgroundColor: TocoPalette.ivory,
            foregroundColor: TocoPalette.cherryDeep,
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(
              horizontal: TocoSpace.lg,
              vertical: TocoSpace.sm,
            ),
          ),
          onPressed: busy || _step != _PaperStep.closed ? null : _reveal,
          icon: const Icon(Icons.description_outlined),
          label: const Text('Abrir mi papelito', textAlign: TextAlign.center),
        ),
      ],
    ),
  );

  Widget _revealed(PersonalDrawResult result) => WorkspaceCard(
    tint: TocoPalette.ivory,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (result.profile?.values.containsKey(ProfileField.avatar) ?? false)
          Center(
            child: ProfileAvatarBadge(
              name: result.recipientName,
              avatar: result.profile!.avatar,
              size: 56,
            ),
          ),
        const SizedBox(height: TocoSpace.sm),
        Text(
          '¡Te Tocó!',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: TocoPalette.cherry),
        ),
        const SizedBox(height: TocoSpace.xs),
        Semantics(
          header: true,
          liveRegion: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scaledWidth =
                  constraints.maxWidth /
                  MediaQuery.textScalerOf(context).scale(16) *
                  16;
              final theme = Theme.of(context).textTheme;
              return Text(
                result.recipientName,
                textAlign: TextAlign.center,
                style: scaledWidth < 170
                    ? theme.titleLarge
                    : theme.headlineMedium,
              );
            },
          ),
        ),
        const SizedBox(height: TocoSpace.md),
        const Divider(height: 1, color: TocoPalette.gold),
        const SizedBox(height: TocoSpace.sm),
        TocoMetaLine(
          Icons.event_outlined,
          MaterialLocalizations.of(context).formatFullDate(result.deliveryDate),
        ),
        if (result.budgetCents != null)
          TocoMetaLine(
            Icons.payments_outlined,
            ExchangeBudget.label(result.budgetCents),
          ),
        const SizedBox(height: TocoSpace.md),
        TocoActionGrid(
          minColumnWidth: 170,
          children: [
            TocoActionButton(
              focusNode: _preferencesFocus,
              icon: Icons.favorite_border,
              label: _showingPreferences ? 'Cerrar gustos' : 'Ver sus gustos',
              onPressed: busy ? null : _preferences,
            ),
            TocoActionButton(
              icon: Icons.visibility_off_outlined,
              label: 'Ocultar papelito',
              onPressed: _hideResult,
            ),
          ],
        ),
      ],
    ),
  );

  Widget _preferencesCard(PersonalDrawResult result) => WorkspaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TocoSectionTitle('Gustos y preferencias'),
        SharedGiftPreferences((notes: result.notes, profile: result.profile)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _conceal();
      },
      child: WorkspacePage(
        title: '¿Quién te Tocó?',
        wrapTitle: true,
        maxWidth: 540,
        children: [
          TocoSectionTitle(widget.giver.name),
          if (widget.exchangeName case final name?) ...[
            Text(name),
            const SizedBox(height: TocoSpace.md),
          ],
          WorkspaceNotice(message: failure, busy: busy),
          if (result == null)
            _unopened()
          else ...[
            _revealed(result),
            if (_showingPreferences) _preferencesCard(result),
          ],
        ],
      ),
    );
  }
}
