import 'package:material_ui/material_ui.dart';

import '../../app/app_config.dart';

class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Image.asset(AppConfig.logo, width: 280, semanticLabel: AppConfig.name),
        const SizedBox(height: 20),
        Text(
          AppConfig.tagline,
          style: Theme.of(context).textTheme.bodyLarge,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
