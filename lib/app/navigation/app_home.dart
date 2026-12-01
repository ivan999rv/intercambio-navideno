import 'package:material_ui/material_ui.dart';

import '../../features/auth/controllers/auth_controller.dart';
import '../../features/startup/startup_page.dart';

class AppHome extends StatelessWidget {
  const AppHome({
    required this.initialize,
    required this.createSession,
    super.key,
  });

  final Future<void> Function() initialize;
  final AuthController Function() createSession;

  @override
  Widget build(BuildContext context) =>
      StartupPage(initialize: initialize, createSession: createSession);
}
