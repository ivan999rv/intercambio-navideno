import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/brand_header.dart';
import '../../../shared/widgets/toco_feedback.dart';

class AuthFormFrame extends StatelessWidget {
  const AuthFormFrame({
    required this.title,
    required this.children,
    this.subtitle,
    this.icon,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: TocoPalette.ivory,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 600;
          final gutter = wide ? TocoSpace.xl : TocoSpace.lg;
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Align(
                alignment: wide ? Alignment.center : Alignment.topCenter,
                child: Padding(
                  padding: EdgeInsets.all(gutter),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Material(
                      color: TocoPalette.white,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(
                          Radius.circular(TocoRadius.feature),
                        ),
                        side: BorderSide(color: TocoPalette.border),
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(
                          wide ? TocoSpace.xxl : TocoSpace.lg,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const BrandHeader(width: 184, showTagline: false),
                            const SizedBox(height: TocoSpace.md),
                            if (icon case final symbol?) ...[
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: TocoIconBadge(icon: symbol),
                              ),
                              const SizedBox(height: TocoSpace.md),
                            ],
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                style: wide
                                    ? theme.textTheme.headlineMedium
                                    : theme.textTheme.headlineSmall,
                              ),
                            ),
                            if (subtitle case final message?) ...[
                              const SizedBox(height: TocoSpace.sm),
                              Text(
                                message,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: TocoPalette.muted,
                                ),
                              ),
                            ],
                            const SizedBox(height: TocoSpace.xl),
                            ...children,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
