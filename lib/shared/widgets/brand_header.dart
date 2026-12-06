import 'package:material_ui/material_ui.dart';

import '../../app/app_config.dart';
import '../../app/theme/toco_theme.dart';

class BrandHeader extends StatelessWidget {
  const BrandHeader({this.width = 240, this.showTagline = true, super.key});

  final double width;
  final bool showTagline;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Image.asset(
          AppConfig.logo,
          width: width,
          semanticLabel: AppConfig.name,
        ),
        if (showTagline) ...[
          const SizedBox(height: TocoSpace.lg),
          Text(
            AppConfig.tagline,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: TocoPalette.goldInk,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}
