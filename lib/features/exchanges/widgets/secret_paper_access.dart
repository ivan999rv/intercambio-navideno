import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../models/draw_result.dart';
import 'folded_paper_painter.dart';

/// Keeps the same placement for the summary and the exchange list.
class ExchangePaperLayout extends StatelessWidget {
  const ExchangePaperLayout({required this.summary, this.papers, super.key});

  final Widget summary;
  final Widget? papers;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final sideBySide =
          constraints.maxWidth >= 560 &&
          MediaQuery.textScalerOf(context).scale(16) <= 24;
      return sideBySide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: summary),
                if (papers case final rail?) ...[
                  const SizedBox(width: TocoSpace.lg),
                  Expanded(child: rail),
                ],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                summary,
                if (papers case final rail?) ...[
                  const SizedBox(height: TocoSpace.md),
                  rail,
                ],
              ],
            );
    },
  );
}

class SecretPaperAccess extends StatefulWidget {
  const SecretPaperAccess({
    required this.givers,
    required this.onOpen,
    super.key,
  });

  final List<DrawGiver> givers;
  final ValueChanged<DrawGiver>? onOpen;

  @override
  State<SecretPaperAccess> createState() => _SecretPaperAccessState();
}

class _SecretPaperAccessState extends State<SecretPaperAccess> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollPapers(double amount) {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    final next = _scroll.offset >= max - 1
        ? 0.0
        : (_scroll.offset + amount).clamp(0.0, max);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(next);
    } else {
      _scroll.animateTo(
        next,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.givers.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final width = (120 + (scale - 1) * 50).clamp(112.0, 178.0);
        final height = 132 + (scale - 1) * 66;
        final extent =
            widget.givers.length * (width + TocoSpace.sm) - TocoSpace.sm;
        final scrollable = extent > constraints.maxWidth;
        return Semantics(
          container: true,
          label: 'Papelitos secretos',
          child: SizedBox(
            height: height,
            child: Row(
              children: [
                Expanded(
                  child: ListView.separated(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.givers.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: TocoSpace.sm),
                    itemBuilder: (_, index) {
                      final giver = widget.givers[index];
                      return SizedBox(
                        width: width,
                        child: _PaperTile(
                          giver: giver,
                          open: widget.onOpen == null
                              ? null
                              : () => widget.onOpen!(giver),
                        ),
                      );
                    },
                  ),
                ),
                if (scrollable)
                  IconButton(
                    tooltip: 'Ver más papelitos',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () => _scrollPapers(width + TocoSpace.sm),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PaperTile extends StatelessWidget {
  const _PaperTile({required this.giver, required this.open});

  final DrawGiver giver;
  final VoidCallback? open;

  @override
  Widget build(BuildContext context) {
    final own = giver.id.startsWith('account_');
    final text = own ? TocoPalette.white : TocoPalette.ink;
    final action = own ? TocoPalette.goldSoft : TocoPalette.cherry;
    final radius = BorderRadius.circular(TocoRadius.control);
    final shape = RoundedRectangleBorder(
      borderRadius: radius,
      side: BorderSide(color: own ? TocoPalette.cherryDeep : TocoPalette.gold),
    );
    return MergeSemantics(
      child: Tooltip(
        message: giver.name,
        excludeFromSemantics: true,
        child: Material(
          color: own ? TocoPalette.cherry : TocoPalette.ivory,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            borderRadius: radius,
            child: Semantics(
              button: true,
              label: 'Abrir papelito de ${giver.name}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.all(TocoSpace.sm),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 82,
                      height: 47,
                      child: CustomPaint(painter: FoldedPaperPainter(0)),
                    ),
                    Flexible(
                      child: Text(
                        giver.name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(color: text),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Abrir',
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: action),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
