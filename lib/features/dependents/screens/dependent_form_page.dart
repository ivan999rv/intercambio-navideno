import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../models/dependent_profile.dart';
import '../repositories/dependents_repository.dart';
import 'dependent_intro.dart';

class DependentFormPage extends StatefulWidget {
  const DependentFormPage({
    required this.repository,
    required this.uid,
    this.profile,
    super.key,
  });

  final DependentsRepository repository;
  final String uid;
  final DependentProfile? profile;

  @override
  State<DependentFormPage> createState() => _DependentFormPageState();
}

class _DependentFormPageState extends State<DependentFormPage>
    with WorkspaceAction<DependentFormPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile?.displayName);
  late final _age = TextEditingController(
    text: widget.profile?.age?.toString(),
  );
  bool _dirty = false;

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    super.dispose();
  }

  void _submit() {
    if (busy || !_form.currentState!.validate()) return;
    final name = _name.text.trim();
    final age = int.tryParse(_age.text.trim());
    act(() async {
      final profile = widget.profile;
      final String message;
      if (profile == null) {
        await widget.repository.createDependent(widget.uid, name, age);
        message = 'Persona registrada.';
      } else {
        final synchronized = await widget.repository.editDependent(
          widget.uid,
          profile.id,
          name,
          age,
        );
        message = synchronized
            ? 'Perfil actualizado.'
            : 'Perfil guardado. Usa Sincronizar vínculos en Grupos vinculados.';
      }
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(message);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final adding = widget.profile == null;
    final colors = Theme.of(context).colorScheme;
    return WorkspaceEdits(
      dirty: _dirty,
      busy: busy,
      child: WorkspacePage(
        title: adding ? 'Agregar persona' : 'Editar perfil',
        maxWidth: 540,
        wrapTitle: true,
        children: [
          DependentIntro(
            icon: adding ? Icons.person_add_outlined : Icons.edit_outlined,
            heading: adding ? 'Que nadie se quede fuera' : 'Datos del perfil',
            description: adding
                ? 'Agrega a alguien sin cuenta propia. Podrás vincular su perfil a tus grupos cuando quieras.'
                : 'Actualiza el nombre o la edad de la persona a tu cargo.',
          ),
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  enabled: !busy,
                  textCapitalization: TextCapitalization.words,
                  maxLength: DependentProfile.maxNameLength,
                  decoration: workspaceField('Nombre'),
                  validator: DependentProfile.validateName,
                  onChanged: (_) => setState(() => _dirty = true),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _age,
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  decoration: workspaceField('Edad (opcional)'),
                  validator: DependentProfile.validateAge,
                  onChanged: (_) => setState(() => _dirty = true),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          WorkspaceCard(
            tint: colors.surfaceContainerLow,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, color: colors.secondary),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'La edad es privada. Puedes decidir si la compartes con quien le regala desde Gustos y privacidad.',
                  ),
                ),
              ],
            ),
          ),
          WorkspaceNotice(message: failure, busy: busy),
          FilledButton(
            onPressed: busy ? null : _submit,
            child: Text(adding ? 'Registrar persona' : 'Guardar perfil'),
          ),
        ],
      ),
    );
  }
}
