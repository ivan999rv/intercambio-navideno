import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';

class DependentIntro extends StatelessWidget {
  const DependentIntro({
    required this.icon,
    required this.description,
    this.heading = 'Que nadie se quede fuera',
    super.key,
  });

  final IconData icon;
  final String heading;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: Color.alphaBlend(
              colors.secondary.withValues(alpha: 0.12),
              colors.surface,
            ),
            foregroundColor: colors.secondary,
            child: Icon(icon),
          ),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(heading, style: theme.textTheme.headlineSmall),
          ),
          const SizedBox(height: 8),
          Text(description),
        ],
      ),
    );
  }
}
