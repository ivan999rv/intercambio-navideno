import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';

class DrawProgressPage extends StatefulWidget {
  const DrawProgressPage({
    required this.exchangeName,
    required this.publish,
    this.ownGift,
    super.key,
  });

  final String exchangeName;
  final Future<void> Function() publish;
  final WidgetBuilder? ownGift;

  @override
  State<DrawProgressPage> createState() => _DrawProgressPageState();
}

class _DrawProgressPageState extends State<DrawProgressPage>
    with SingleTickerProviderStateMixin, WorkspaceAction<DrawProgressPage> {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2350),
  );
  Timer? _slowTimer;
  bool _completed = false;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_run());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAnimation();
  }

  void _updateAnimation() {
    final animate = busy && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!animate && _motion.isAnimating) {
      _motion.stop();
    }
  }

  Future<void> _run() async {
    if (busy || _completed) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    setState(() => _slow = false);
    _slowTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && busy) setState(() => _slow = true);
    });
    try {
      await act(() async {
        _updateAnimation();
        await Future.wait<void>([
          widget.publish(),
          if (!reduced)
            Future<void>.delayed(const Duration(milliseconds: 1050)),
        ], eagerError: true);
        if (mounted) setState(() => _completed = true);
      });
    } finally {
      _slowTimer?.cancel();
      if (mounted) _updateAnimation();
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return WorkspacePage(
      title: 'Sorteo de regalos',
      wrapTitle: true,
      maxWidth: 540,
      children: [
        TocoSectionTitle(widget.exchangeName),
        WorkspaceCard(
          tint: TocoPalette.ivory,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_completed)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: reduced ? 1 : 0.88, end: 1),
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 360),
                  curve: Curves.easeOutCubic,
                  builder: (_, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: const Center(
                    child: TocoIconBadge(
                      icon: Icons.check_rounded,
                      size: 68,
                      color: TocoPalette.cherryDeep,
                      background: TocoPalette.cherrySoft,
                    ),
                  ),
                )
              else if (failure == null)
                _MixingPapers(progress: _motion, still: reduced),
              const SizedBox(height: TocoSpace.lg),
              Semantics(
                liveRegion: true,
                header: true,
                child: Text(
                  _completed
                      ? '¡El sorteo está listo!'
                      : failure == null
                      ? 'Mezclando los papelitos'
                      : 'Sorteo sin confirmar',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: TocoSpace.sm),
              if (_completed)
                const Text(
                  'La sorpresa está esperando por cada participante.',
                  textAlign: TextAlign.center,
                )
              else if (failure != null)
                WorkspaceNotice(message: failure)
              else
                Text(
                  _slow
                      ? 'El servidor sigue trabajando. Puedes volver al intercambio mientras se completa.'
                      : 'Esperando la confirmación del servidor.',
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: TocoSpace.lg),
              if (_completed && widget.ownGift != null)
                TocoActionButton(
                  icon: Icons.card_giftcard_outlined,
                  label: 'Ver mi regalo',
                  primary: true,
                  onPressed: () => Navigator.of(context)
                      .push<void>(MaterialPageRoute(builder: widget.ownGift!)),
                ),
              if (failure != null)
                TocoActionButton(
                  icon: Icons.refresh,
                  label: 'Reintentar sorteo',
                  primary: true,
                  onPressed: _run,
                ),
              TocoNavigationRow(
                icon: Icons.arrow_back,
                label: 'Volver al intercambio',
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MixingPapers extends StatelessWidget {
  const _MixingPapers({required this.progress, required this.still});

  final Animation<double> progress;
  final bool still;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: 174,
      child: Center(
        child: SizedBox(
          width: 218,
          height: 152,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 172,
                height: 124,
                decoration: BoxDecoration(
                  color: TocoPalette.cherry,
                  borderRadius: BorderRadius.circular(TocoRadius.feature),
                  border: Border.all(color: TocoPalette.gold, width: 2),
                ),
              ),
              AnimatedBuilder(
                animation: progress,
                builder: (context, _) => Stack(
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < 5; i++)
                      Builder(
                        builder: (_) {
                          final phase =
                              2 *
                              math.pi *
                              ((still ? 0.17 : progress.value) + i / 5);
                          return Transform.translate(
                            offset: Offset(
                              39 * math.cos(phase),
                              28 * math.sin(phase),
                            ),
                            child: Transform.rotate(
                              angle: 0.19 * math.sin(phase + i),
                              child: Container(
                                width: 46,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: i.isEven
                                      ? TocoPalette.ivory
                                      : TocoPalette.goldSoft,
                                  border: Border.all(color: TocoPalette.gold),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: const Align(
                                  alignment: Alignment.center,
                                  child: SizedBox(
                                    width: 20,
                                    child: Divider(
                                      height: 1,
                                      color: TocoPalette.gold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
