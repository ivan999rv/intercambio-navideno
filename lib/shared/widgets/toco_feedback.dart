import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import 'workspace_widgets.dart';

class TocoIconBadge extends StatelessWidget {
  const TocoIconBadge({
    required this.icon,
    this.color = TocoPalette.goldInk,
    this.background = TocoPalette.goldSoft,
    this.size = 44,
    super.key,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(TocoRadius.control),
      ),
      child: Icon(icon, color: color, size: 22),
    ),
  );
}

class TocoStatusBadge extends StatelessWidget {
  const TocoStatusBadge(
    this.label, {
    this.color = TocoPalette.goldInk,
    this.background = TocoPalette.goldSoft,
    super.key,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(TocoRadius.control),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TocoSpace.sm,
        vertical: TocoSpace.xs,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    ),
  );
}

class TocoEmptyState extends StatelessWidget {
  const TocoEmptyState({
    required this.icon,
    required this.title,
    required this.message,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return WorkspaceCard(
      margin: EdgeInsets.zero,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TocoIconBadge(icon: icon),
          const SizedBox(width: TocoSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: TocoSpace.xs),
                Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
