import 'package:material_ui/material_ui.dart';

import '../../../app/app_config.dart';
import '../../../shared/widgets/brand_header.dart';
import '../../../shared/widgets/centered_content.dart';

class AuthFormFrame extends StatelessWidget {
  const AuthFormFrame({
    required this.title,
    required this.children,
    this.showTagline = false,
    super.key,
  });

  final String title;
  final List<Widget> children;
  final bool showTagline;

  @override
  Widget build(BuildContext context) => CenteredContent(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTagline)
          const BrandHeader()
        else
          Center(
            child: Image.asset(
              AppConfig.logo,
              width: 224,
              semanticLabel: AppConfig.name,
            ),
          ),
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 24),
        ...children,
      ],
    ),
  );
}
