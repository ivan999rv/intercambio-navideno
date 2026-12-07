import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/workspace_widgets.dart';
import 'android_push_controller.dart';

class PushSettingsSection extends StatelessWidget {
  const PushSettingsSection({required this.controller, super.key});

  final AndroidPushController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      final settings = controller.settings;
      final busy = controller.busy;
      return WorkspaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const WorkspaceHeading('Notificaciones'),
            const Text(
              'La campana de Tocó sigue recibiendo avisos aunque desactives el push.',
            ),
            WorkspaceNotice(
              message: controller.error,
              onRetry: controller.refresh,
              busy: busy,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notificaciones push'),
              value: settings.enabled,
              onChanged: busy
                  ? null
                  : (value) =>
                        controller.change(settings.change(enabled: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Actividad'),
              subtitle: const Text('Cambios de tus grupos e intercambios.'),
              value: settings.activity,
              onChanged: busy || !settings.enabled
                  ? null
                  : (value) =>
                        controller.change(settings.change(activity: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Recordatorios'),
              subtitle: const Text('Avisos antes y después de la entrega.'),
              value: settings.reminders,
              onChanged: busy || !settings.enabled
                  ? null
                  : (value) =>
                        controller.change(settings.change(reminders: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Novedades del papelito'),
              subtitle: const Text(
                'Cambios en la información que te comparten.',
              ),
              value: settings.paper,
              onChanged: busy || !settings.enabled
                  ? null
                  : (value) => controller.change(settings.change(paper: value)),
            ),
            Text(
              controller.permitted
                  ? 'Android permite las notificaciones.'
                  : 'Android no permite las notificaciones.',
            ),
            TextButton(
              onPressed: busy ? null : controller.openSettings,
              child: const Text('Abrir ajustes de Android'),
            ),
          ],
        ),
      );
    },
  );
}
