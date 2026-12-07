import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/workspace_widgets.dart';
import '../auth/models/auth_user.dart';
import '../groups/repositories/workspace_repository.dart';
import '../groups/screens/group_form_page.dart';
import 'platform_repository.dart';

class GroupCreationPage extends StatefulWidget {
  const GroupCreationPage({
    required this.platform,
    required this.workspace,
    required this.user,
    super.key,
  });
  final PlatformRepository platform;
  final WorkspaceRepository workspace;
  final AuthUser user;

  @override
  State<GroupCreationPage> createState() => _GroupCreationPageState();
}

class _GroupCreationPageState extends State<GroupCreationPage>
    with WorkspaceAction<GroupCreationPage> {
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();
  late final _access = widget.platform.watchAccess(widget.user.uid);
  late final _admin = widget.platform.watchAdmin(widget.user.uid);
  late final _id = _groupId();
  var _savingGroup = false;
  var _completedGroup = false;

  String _groupId() {
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    return List.generate(
      20,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<String> _create(String name, String description) async {
    _savingGroup = true;
    try {
      final id = await widget.platform.createGroup(_id, name, description);
      _completedGroup = true;
      return id;
    } finally {
      if (mounted) {
        setState(() {
          _savingGroup = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: _admin,
    builder: (_, admin) => StreamBuilder<CreationAccess>(
      stream: _access,
      builder: (_, access) {
        if (_savingGroup ||
            _completedGroup ||
            admin.data == true ||
            access.data?.authorized == true) {
          return GroupFormPage(
            repository: widget.workspace,
            user: widget.user,
            create: _create,
          );
        }
        final data = access.data;
        final retryAt = data?.retryAt;
        final cooling =
            retryAt != null &&
            retryAt.isAfter(DateTime.now()) &&
            data?.status == 'rejected';
        return WorkspacePage(
          title: 'Autorización para crear grupos',
          wrapTitle: true,
          maxWidth: 600,
          children: [
            if (access.hasError || admin.hasError)
              const WorkspaceNotice(
                message: 'No pudimos comprobar la autorización.',
              )
            else if (data == null || admin.data == null)
              const WorkspaceNotice(busy: true)
            else ...[
              const Text(
                'Solicita autorización para crear un grupo. Puedes seguir usando tus grupos e intercambios mientras se revisa la solicitud.',
              ),
              const SizedBox(height: 12),
              WorkspaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estado de la solicitud',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(creationStatus(data.status)),
                    if (data.reason case final reason? when reason.isNotEmpty)
                      Text(reason),
                    if (cooling)
                      const Text(
                        'Puedes volver a solicitar autorización 24 horas después del rechazo.',
                      ),
                  ],
                ),
              ),
              WorkspaceNotice(message: failure, busy: busy),
              if (data.status == 'pending')
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => act(() async {
                          await widget.platform.action('cancel');
                        }),
                  child: const Text('Cancelar solicitud'),
                )
              else if (!cooling) ...[
                Form(
                  key: _form,
                  child: TextFormField(
                    controller: _reason,
                    enabled: !busy,
                    decoration: workspaceField('Motivo de la solicitud'),
                    maxLength: 500,
                    maxLines: 4,
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Escribe el motivo de la solicitud.'
                        : null,
                  ),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () {
                          if (!_form.currentState!.validate()) return;
                          act(() async {
                            await widget.platform.action('request', {
                              'reason': _reason.text,
                            });
                            if (mounted) _reason.clear();
                          });
                        },
                  child: const Text('Solicitar autorización'),
                ),
              ],
            ],
          ],
        );
      },
    ),
  );
}
