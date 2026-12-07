import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import '../../shared/widgets/workspace_widgets.dart';
import '../auth/controllers/auth_controller.dart';
import '../auth/widgets/auth_link.dart';
import '../auth/widgets/auth_notices.dart';
import '../dependents/models/dependent_profile.dart';
import '../notifications/android_push_controller.dart';
import '../notifications/push_settings_section.dart';
import '../platform/platform_repository.dart';
import '../platform/superadmin_page.dart';
import '../profiles/personal_details.dart';
import '../profiles/personal_profiles_repository.dart';
import '../profiles/profile_avatar_badge.dart';
import '../profiles/profile_sections.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({
    required this.controller,
    this.repository,
    this.platform,
    this.androidPush,
    super.key,
  });

  final AuthController controller;
  final PersonalProfilesRepository? repository;
  final PlatformRepository? platform;
  final AndroidPushController? androidPush;

  Future<void> _rename(BuildContext context, String name) async {
    final changed = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _ProfileNameDialog(name: name),
    );
    if (changed != null && changed != name && context.mounted) {
      await controller.renameProfile(changed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = controller.user!;
    final name = user.displayName?.trim() ?? '';
    final store = repository;
    Widget header(PersonalDetails details) => WorkspaceCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProfileAvatarBadge(
            name: name,
            avatar: details.avatar,
            photoUrl: user.photoUrl,
            size: 64,
          ),
          const SizedBox(width: TocoSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Tu perfil' : name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (user.email.isNotEmpty) Text(user.email),
                if (store != null)
                  TextButton(
                    onPressed: controller.busy
                        ? null
                        : () => _rename(context, name),
                    child: const Text('Editar nombre'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return WorkspaceContent(
      maxWidth: 700,
      children: [
        const WorkspaceHeading('Mi perfil'),
        if (store == null)
          header(const PersonalDetails())
        else
          ProfileSections(
            key: ValueKey(user.uid),
            repository: store,
            uid: user.uid,
            name: name,
            photoUrl: user.photoUrl,
            header: header,
          ),
        AuthNotices(message: controller.message, busy: controller.busy),
        if (androidPush case final push?) PushSettingsSection(controller: push),
        if (platform case final store?)
          StreamBuilder<bool>(
            stream: store.watchAdmin(user.uid),
            builder: (context, snapshot) => snapshot.data == true
                ? WorkspaceCard(
                    child: TextButton.icon(
                      icon: const Icon(Icons.admin_panel_settings_outlined),
                      label: const Text('Superadministración'),
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) =>
                              SuperadminPage(repository: store, uid: user.uid),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        if (controller.profileMessage case final message?) ...[
          AuthNotices(message: message, busy: controller.savingProfile),
          AuthLink(
            label: 'Reintentar guardar perfil',
            onPressed: controller.savingProfile ? null : controller.syncProfile,
          ),
        ],
        OutlinedButton(
          onPressed: controller.busy ? null : controller.signOut,
          child: const Text('Cerrar sesión'),
        ),
      ],
    );
  }
}

class _ProfileNameDialog extends StatefulWidget {
  const _ProfileNameDialog({required this.name});

  final String name;

  @override
  State<_ProfileNameDialog> createState() => _ProfileNameDialogState();
}

class _ProfileNameDialogState extends State<_ProfileNameDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.of(context).pop(_name.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Editar nombre'),
    scrollable: true,
    content: Form(
      key: _form,
      child: TextFormField(
        controller: _name,
        textCapitalization: TextCapitalization.words,
        decoration: workspaceField('Nombre'),
        maxLength: DependentProfile.maxNameLength,
        validator: DependentProfile.validateName,
        onFieldSubmitted: (_) => _submit(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Guardar')),
    ],
  );
}
