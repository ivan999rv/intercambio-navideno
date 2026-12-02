import 'package:material_ui/material_ui.dart';

import '../auth/controllers/auth_controller.dart';
import '../groups/repositories/workspace_repository.dart';
import 'dashboard_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({required this.controller, this.repository, super.key});

  final AuthController controller;
  final WorkspaceRepository? repository;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler<Object?>(
    onPopWithResult: (value) => _navigator.currentState?.pop(value),
    child: Navigator(
      key: _navigator,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => DashboardPage(
          controller: widget.controller,
          repository: widget.repository,
        ),
      ),
    ),
  );
}
