import 'package:material_ui/material_ui.dart';

import '../../../app/app_config.dart';
import '../../../app/theme/toco_theme.dart';

class HomeHero extends StatelessWidget {
  const HomeHero({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final wide = width >= 540;
      final compact = width < 310;
      final stacked =
          width < 265 || MediaQuery.textScalerOf(context).scale(16) > 22;
      final theme = Theme.of(context);
      final title = wide
          ? theme.textTheme.displaySmall
          : theme.textTheme.headlineMedium?.copyWith(
              fontSize: compact ? 23 : 27,
            );
      final copy = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: TocoSpace.xxl,
            height: 2,
            decoration: const ShapeDecoration(
              color: TocoPalette.gold,
              shape: StadiumBorder(),
            ),
          ),
          const SizedBox(height: TocoSpace.md),
          Text(
            AppConfig.tagline,
            style: title?.copyWith(color: TocoPalette.white),
          ),
          const SizedBox(height: TocoSpace.sm),
          Text(
            'Crea momentos inolvidables con quienes más quieres.',
            style:
                (compact
                        ? theme.textTheme.bodyMedium
                        : theme.textTheme.bodyLarge)
                    ?.copyWith(color: const Color(0xFFFFEAD8)),
          ),
        ],
      );
      final artSize = switch ((stacked, wide)) {
        (true, _) => const Size(120, 100),
        (_, true) => const Size(242, 170),
        _ =>
          compact
              ? const Size(84, 100)
              : Size((width * .35).clamp(90.0, 160.0), 132),
      };
      final gift = SizedBox.fromSize(
        size: artSize,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              colors: [Color(0x30E4B56B), Color(0x00E4B56B)],
              radius: .57,
            ),
          ),
          child: Image.asset(
            'assets/images/gift_closed.webp',
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        ),
      );
      return ClipRRect(
        borderRadius: BorderRadius.circular(TocoRadius.feature),
        child: ColoredBox(
          color: TocoPalette.cherry,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: wide ? TocoSpace.xxl : TocoSpace.lg,
              vertical: TocoSpace.lg,
            ),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      copy,
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: gift,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: copy),
                      const SizedBox(width: TocoSpace.sm),
                      gift,
                    ],
                  ),
          ),
        ),
      );
    },
  );
}
