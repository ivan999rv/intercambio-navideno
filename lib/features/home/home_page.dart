import 'package:flutter/widgets.dart';

import '../../shared/widgets/brand_header.dart';
import '../../shared/widgets/centered_content.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const CenteredContent(child: BrandHeader());
  }
}
