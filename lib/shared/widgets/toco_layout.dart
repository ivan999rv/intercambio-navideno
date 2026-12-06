import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import 'toco_feedback.dart';

class TocoActionGrid extends StatelessWidget {
  const TocoActionGrid({
    required this.children,
    this.maxColumns = 2,
    this.minColumnWidth = 132,
    super.key,
  });

  final List<Widget> children;
  final int maxColumns;
  final double minColumnWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaledWidth = MediaQuery.textScalerOf(context)
          .scale(minColumnWidth);
      final columns =
          ((constraints.maxWidth + TocoSpace.sm) / (scaledWidth + TocoSpace.sm))
              .floor()
              .clamp(1, maxColumns);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var start = 0; start < children.length; start += columns) ...[
            if (start > 0) const SizedBox(height: TocoSpace.sm),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) const SizedBox(width: TocoSpace.sm),
                    Expanded(
                      child: start + column < children.length
                          ? children[start + column]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class TocoActionButton extends StatelessWidget {
  const TocoActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.soft = false,
    this.labelLines = 1,
    this.focusNode,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool soft;
  final int labelLines;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: TocoSpace.md, vertical: TocoSpace.sm),
      ),
      alignment: soft ? Alignment.center : AlignmentDirectional.centerStart,
    );
    final glyph = ExcludeSemantics(child: Icon(icon, size: 20));
    if (soft) {
      return FilledButton.tonal(
        onPressed: onPressed,
        focusNode: focusNode,
        style: style.merge(
          FilledButton.styleFrom(
            backgroundColor: TocoPalette.cherrySoft,
            foregroundColor: TocoPalette.cherryDeep,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            glyph,
            const SizedBox(height: TocoSpace.xs),
            Text(label, textAlign: TextAlign.center),
          ],
        ),
      );
    }
    final textStyle = Theme.of(context).textTheme.labelLarge;
    final labelHeight =
        MediaQuery.textScalerOf(context).scale(textStyle?.fontSize ?? 14) *
        (textStyle?.height ?? 1.25) *
        labelLines;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        glyph,
        const SizedBox(width: TocoSpace.sm),
        Flexible(
          child: labelLines == 1
              ? Text(label)
              : ConstrainedBox(
                  constraints: BoxConstraints(minHeight: labelHeight),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(label),
                  ),
                ),
        ),
      ],
    );
    return primary
        ? FilledButton(
            onPressed: onPressed,
            focusNode: focusNode,
            style: style,
            child: content,
          )
        : OutlinedButton(
            onPressed: onPressed,
            focusNode: focusNode,
            style: style,
            child: content,
          );
  }
}

class TocoItemHeading extends StatelessWidget {
  const TocoItemHeading({
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    super.key,
  });

  final Widget leading;
  final String title;
  final Widget? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      leading,
      const SizedBox(width: TocoSpace.md),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (subtitle != null) ...[
              const SizedBox(height: TocoSpace.xs),
              subtitle!,
            ],
          ],
        ),
      ),
      if (trailing != null) ...[const SizedBox(width: TocoSpace.xs), trailing!],
    ],
  );
}

class TocoMetaLine extends StatelessWidget {
  const TocoMetaLine(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: TocoSpace.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 18, color: TocoPalette.muted)),
        const SizedBox(width: TocoSpace.sm),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: TocoPalette.muted),
          ),
        ),
      ],
    ),
  );
}

class TocoNavigationRow extends StatelessWidget {
  const TocoNavigationRow({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: TocoSpace.sm),
      minimumSize: const Size(48, 48),
    ),
    child: Row(
      children: [
        ExcludeSemantics(child: Icon(icon, size: 20)),
        const SizedBox(width: TocoSpace.sm),
        Expanded(child: Text(label)),
        const SizedBox(width: TocoSpace.xs),
        const ExcludeSemantics(child: Icon(Icons.chevron_right, size: 20)),
      ],
    ),
  );
}

class TocoSectionTitle extends StatelessWidget {
  const TocoSectionTitle(this.title, {this.count, this.action, super.key});
  final String title;
  final int? count;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: TocoSpace.md, bottom: TocoSpace.sm),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
        ),
        if (count case final count?) TocoStatusBadge('$count'),
        if (action != null) ...[const SizedBox(width: TocoSpace.xs), action!],
      ],
    ),
  );
}
