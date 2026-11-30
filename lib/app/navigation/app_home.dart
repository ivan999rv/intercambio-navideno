import 'package:material_ui/material_ui.dart';

import '../../features/startup/startup_page.dart';

class AppHome extends StatelessWidget {
  const AppHome({required this.initialize, super.key});

  final Future<void> Function() initialize;

  @override
  Widget build(BuildContext context) => StartupPage(initialize: initialize);
}
