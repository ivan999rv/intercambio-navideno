import 'package:material_ui/material_ui.dart';

import '../features/auth/controllers/auth_controller.dart';
import 'app_config.dart';
import 'navigation/app_home.dart';
import 'theme/toco_theme.dart';

class TocoApp extends StatelessWidget {
  const TocoApp({
    required this.initialize,
    required this.createSession,
    super.key,
  });

  final Future<void> Function() initialize;
  final AuthController Function() createSession;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.name,
      debugShowCheckedModeBanner: false,
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: TocoTheme.light,
      home: AppHome(initialize: initialize, createSession: createSession),
    );
  }
}
