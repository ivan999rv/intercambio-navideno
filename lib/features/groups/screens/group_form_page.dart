import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/toco_feedback.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../auth/models/auth_user.dart';
import '../models/family_group.dart';
import '../repositories/workspace_repository.dart';

class GroupFormPage extends StatefulWidget {
  const GroupFormPage({
    required this.repository,
    required this.user,
    this.existing,
    this.create,
    super.key,
  });

  final WorkspaceRepository repository;
  final AuthUser user;
  final FamilyGroup? existing;
  final Future<String> Function(String, String)? create;

  @override
  State<GroupFormPage> createState() => _GroupFormPageState();
}

class _GroupFormPageState extends State<GroupFormPage>
    with WorkspaceAction<GroupFormPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _description = TextEditingController(
    text: widget.existing?.description,
  );
  bool _dirty = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    if (busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    act(() async {
      final existing = widget.existing;
      final id = existing == null
          ? await (widget.create?.call(_name.text, _description.text) ??
                widget.repository.createGroup(
                  widget.user,
                  _name.text,
                  _description.text,
                ))
          : existing.id;
      if (existing != null) {
        await widget.repository.editGroup(id, _name.text, _description.text);
      }
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) => WorkspaceEdits(
    dirty: _dirty,
    busy: busy,
    child: WorkspacePage(
      title: widget.existing == null ? 'Crear grupo' : 'Editar grupo',
      maxWidth: 520,
      children: [
        WorkspaceCard(
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TocoIconBadge(icon: Icons.groups_outlined),
                const SizedBox(height: 16),
                NameDescriptionFields(
                  name: _name,
                  description: _description,
                  nameLabel: 'Nombre del grupo',
                  onChanged: (_) => setState(() => _dirty = true),
                ),
              ],
            ),
          ),
        ),
        WorkspaceNotice(message: failure, busy: busy),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: busy ? null : _submit,
          child: Text(
            widget.existing == null ? 'Crear grupo' : 'Guardar cambios',
          ),
        ),
      ],
    ),
  );
}
