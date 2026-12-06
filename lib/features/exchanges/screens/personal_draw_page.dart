import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/profile_avatar_badge.dart';
import '../models/draw_result.dart';
import '../models/exchange_budget.dart';
import '../models/exchange_participation.dart';
import '../repositories/draw_results_repository.dart';

const closedGiftArtwork = 'assets/images/gift_closed.webp';
const openGiftArtwork = 'assets/images/gift_open.webp';

class SecretGiftCard extends StatelessWidget {
  const SecretGiftCard({required this.name, required this.onOpen, super.key});

  final String name;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => WorkspaceCard(
    tint: TocoPalette.ivory,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TocoItemHeading(
          leading: Image.asset(
            closedGiftArtwork,
            width: 54,
            height: 62,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
          title: name,
          subtitle: const Text('Tu sorpresa te espera.'),
        ),
        const SizedBox(height: TocoSpace.md),
        TocoActionButton(
          icon: Icons.card_giftcard_outlined,
          label: 'Abrir mi regalo',
          primary: true,
          onPressed: onOpen,
        ),
      ],
    ),
  );
}

class PersonalDrawPage extends StatefulWidget {
  const PersonalDrawPage({
    required this.repository,
    required this.groupId,
    required this.exchangeId,
    required this.giver,
    this.exchangeName,
    this.openOnEntry = false,
    super.key,
  });

  final DrawResultsRepository repository;
  final String groupId;
  final String exchangeId;
  final DrawGiver giver;
  final String? exchangeName;
  final bool openOnEntry;

  @override
  State<PersonalDrawPage> createState() => _PersonalDrawPageState();
}

enum _GiftStep { closed, opening, folded, unfolding, revealed }

class _PersonalDrawPageState extends State<PersonalDrawPage>
    with SingleTickerProviderStateMixin, WorkspaceAction<PersonalDrawPage> {
  late final AnimationController _motion = AnimationController(vsync: this);
  late final AppLifecycleListener _lifecycle;
  _GiftStep _step = _GiftStep.closed;
  PersonalDrawResult? _result;
  bool _showingPreferences = false;
  bool _opened = false;
  int _generation = 0;
  final _giftFocus = FocusNode(debugLabel: 'Abrir mi regalo');
  final _paperFocus = FocusNode(debugLabel: 'Abrir papelito');
  final _preferencesFocus = FocusNode(debugLabel: 'Ver sus gustos');

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _conceal();
      },
    );
    if (widget.openOnEntry) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _generation == 0) _open();
      });
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _motion.dispose();
    _giftFocus.dispose();
    _paperFocus.dispose();
    _preferencesFocus.dispose();
    _result = null;
    super.dispose();
  }

  void _conceal() {
    _generation++;
    _motion.stop();
    setState(() {
      _step = _GiftStep.closed;
      _result = null;
      _showingPreferences = false;
      failure = null;
    });
  }

  bool _current(int ticket) =>
      mounted &&
      ticket == _generation &&
      ModalRoute.of(context)?.isCurrent == true;

  bool get _keyboard =>
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  void _focusAfterFrame(FocusNode node, _GiftStep step, int ticket) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current(ticket) && _step == step) node.requestFocus();
    });
  }

  void _hideResult() {
    final restoreFocus = _keyboard;
    _conceal();
    if (restoreFocus) {
      _focusAfterFrame(_giftFocus, _GiftStep.closed, _generation);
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

  Future<void> _open() async {
    if (_step != _GiftStep.closed || busy) return;
    final ticket = _generation;
    final restoreFocus = _giftFocus.hasFocus || _keyboard;
    setState(() {
      failure = null;
      _step = _GiftStep.opening;
    });
    final finished = await _play(Duration(milliseconds: _opened ? 210 : 570));
    if (finished && _current(ticket)) {
      setState(() => _step = _GiftStep.folded);
      if (restoreFocus) _focusAfterFrame(_paperFocus, _GiftStep.folded, ticket);
    }
  }

  Future<PersonalDrawResult> _read() => widget.repository.personalResult(
    widget.groupId,
    widget.exchangeId,
    widget.giver.id,
    includeProfile: true,
  );

  Future<void> _reveal() async {
    if (_step != _GiftStep.folded || busy) return;
    final ticket = _generation;
    final restoreFocus = _paperFocus.hasFocus || _keyboard;
    setState(() => _step = _GiftStep.unfolding);
    await act(() async {
      final (result, finished) = await (
        _read(),
        _play(Duration(milliseconds: _opened ? 180 : 520)),
      ).wait;
      if (!finished || !_current(ticket)) return;
      setState(() {
        _result = result;
        _opened = true;
        _step = _GiftStep.revealed;
      });
    });
    if (_current(ticket) && _step == _GiftStep.unfolding) {
      setState(() => _step = _GiftStep.folded);
    }
    if (_current(ticket) && restoreFocus) {
      final focus = _step == _GiftStep.revealed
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
          _focusAfterFrame(_giftFocus, _GiftStep.closed, _generation);
        }
      } else if (_current(ticket) && restoreFocus) {
        _focusAfterFrame(_preferencesFocus, _GiftStep.revealed, ticket);
      }
    }
  }

  Widget _gift() => AnimatedBuilder(
    animation: _motion,
    builder: (context, _) {
      final value = Curves.easeInOutCubic.transform(_motion.value);
      final closed = _step == _GiftStep.closed;
      final opening = _step == _GiftStep.opening;
      final lifted = 1 - (2 * value - 1).abs();
      return SizedBox(
        height: 180,
        width: 212,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (opening || closed)
              Opacity(
                opacity: closed ? 1 : 1 - value,
                child: Transform.rotate(
                  angle: opening ? -0.055 * lifted : 0,
                  child: Transform.scale(
                    scale: opening ? 1 + 0.09 * lifted : 1,
                    child: Image.asset(
                      closedGiftArtwork,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
            if (!closed)
              Opacity(
                opacity: opening ? value : 1,
                child: Image.asset(
                  openGiftArtwork,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _foldedPaper() => AnimatedBuilder(
    animation: _motion,
    builder: (context, child) {
      final angle = _step == _GiftStep.unfolding
          ? (1 - Curves.easeOutCubic.transform(_motion.value)) * 0.7
          : 0.7;
      return Transform(
        alignment: Alignment.topCenter,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..rotateX(angle),
        child: child,
      );
    },
    child: ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TocoSpace.xxl,
          vertical: TocoSpace.md,
        ),
        decoration: BoxDecoration(
          color: TocoPalette.goldSoft,
          borderRadius: BorderRadius.circular(TocoRadius.control),
          border: Border.all(color: TocoPalette.gold),
        ),
        child: const Icon(Icons.lock_outline, color: TocoPalette.goldInk),
      ),
    ),
  );

  Widget _unopened() {
    final closed = _step == _GiftStep.closed;
    final folded = _step == _GiftStep.folded;
    return WorkspaceCard(
      tint: TocoPalette.ivory,
      child: Column(
        children: [
          _gift(),
          if (_step == _GiftStep.folded || _step == _GiftStep.unfolding)
            _foldedPaper(),
          const SizedBox(height: TocoSpace.lg),
          Text(
            closed ? 'Tu sorpresa te espera.' : 'Tu papelito secreto',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: TocoSpace.md),
          TocoActionButton(
            key: ValueKey(closed),
            focusNode: closed ? _giftFocus : _paperFocus,
            icon: closed ? Icons.card_giftcard_outlined : Icons.mail_outline,
            label: closed ? 'Abrir mi regalo' : 'Abrir papelito',
            primary: true,
            onPressed: busy
                ? null
                : closed
                ? _open
                : folded
                ? _reveal
                : null,
          ),
        ],
      ),
    );
  }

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
          child: Text(
            result.recipientName,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: TocoSpace.md),
        const Divider(height: 1, color: TocoPalette.gold),
        const SizedBox(height: TocoSpace.sm),
        TocoMetaLine(
          Icons.event_outlined,
          MaterialLocalizations.of(context).formatFullDate(result.deliveryDate),
        ),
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
              label: 'Ocultar resultado',
              onPressed: _hideResult,
            ),
          ],
        ),
      ],
    ),
  );

  Widget _preferencesCard(PersonalDrawResult result) {
    final items = <(String, String)>[
      for (final field in GiftField.values)
        if (result.notes?.value(field) case final String value
            when value.trim().isNotEmpty)
          (field.label, value),
      if (result.profile case final profile?)
        for (final field in [
          ProfileField.about,
          ProfileField.hobbies,
          ProfileField.colors,
          ProfileField.clothing,
          ProfileField.pants,
          ProfileField.shoeSize,
          ProfileField.age,
        ])
          if (profile.text(field) case final value when value.trim().isNotEmpty)
            (
              field.label,
              field == ProfileField.shoeSize &&
                      profile.text(ProfileField.shoeSystem).isNotEmpty
                  ? '$value ${profile.text(ProfileField.shoeSystem)}'
                  : value,
            ),
    ];
    return WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TocoSectionTitle('Gustos y preferencias'),
          if (items.isEmpty) const Text('Aún no hay preferencias compartidas.'),
          for (final (index, item) in items.indexed) ...[
            if (index > 0) const Divider(height: TocoSpace.xl),
            Text(item.$1, style: Theme.of(context).textTheme.titleSmall),
            Text(item.$2),
          ],
        ],
      ),
    );
  }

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
