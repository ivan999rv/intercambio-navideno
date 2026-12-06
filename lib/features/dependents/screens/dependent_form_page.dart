import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/workspace_widgets.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/profile_section_page.dart';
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
  late final _name = TextEditingController();
  late final _age = TextEditingController();
  bool _dirty = false;
  bool? _shareAge;
  late Future<PersonalDetails> _details = _loadDetails();

  Future<PersonalDetails> _loadDetails() {
    final request = widget.repository.loadDependentDetails(
      widget.uid,
      widget.profile!.id,
    );
    request.ignore();
    return request;
  }

  @override
  void dispose() {
    if (widget.profile == null) {
      _name.dispose();
      _age.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (busy || !_form.currentState!.validate()) return;
    final name = _name.text.trim();
    final age = int.tryParse(_age.text.trim());
    act(() async {
      await widget.repository.createDependent(
        widget.uid,
        name,
        age,
        shareAge: _shareAge,
      );
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop('Persona registrada.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.profile case final profile?) {
      return FutureBuilder<PersonalDetails>(
        future: _details,
        builder: (_, snapshot) {
          if (snapshot.data case final details?) {
            return ProfileSectionPage.forDependent(
              profile: profile,
              details: details,
              saveDependent: (name, age, changes) async {
                final synchronized = await widget.repository.editDependent(
                  widget.uid,
                  profile,
                  name,
                  age,
                  changes: changes,
                );
                return synchronized
                    ? 'Perfil actualizado.'
                    : 'Perfil guardado. Usa Sincronizar vínculos en Grupos vinculados.';
              },
            );
          }
          return WorkspacePage(
            title: 'Editar perfil de ${profile.displayName}',
            wrapTitle: true,
            children: [
              if (snapshot.hasError)
                WorkspaceNotice(
                  message: workspaceMessage(snapshot.error!),
                  onRetry: () => setState(() {
                    _details = _loadDetails();
                  }),
                )
              else
                const WorkspaceNotice(busy: true),
            ],
          );
        },
      );
    }
    final colors = Theme.of(context).colorScheme;
    final validAge =
        DependentProfile.validateAge(_age.text) == null &&
        _age.text.trim().isNotEmpty;
    return WorkspaceEdits(
      dirty: _dirty,
      busy: busy,
      child: WorkspacePage(
        title: 'Agregar persona',
        maxWidth: 540,
        wrapTitle: true,
        children: [
          const DependentIntro(
            icon: Icons.person_add_outlined,
            heading: 'Que nadie se quede fuera',
            description: 'Agrega a alguien sin cuenta propia. Podrás vincular su perfil a tus grupos cuando quieras.',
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
          SwitchListTile(
            title: const Text('Compartir edad'),
            contentPadding: EdgeInsets.zero,
            value: validAge && (_shareAge ?? true),
            onChanged: busy || !validAge
                ? null
                : (value) => setState(() {
                    _shareAge = value;
                    _dirty = true;
                  }),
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
                    'La edad es opcional. Si la compartes, pueden verla quienes administran el intercambio y, tras el sorteo, quien le regala.',
                  ),
                ),
              ],
            ),
          ),
          WorkspaceNotice(message: failure, busy: busy),
          FilledButton(
            onPressed: busy ? null : _submit,
            child: const Text('Registrar persona'),
          ),
        ],
      ),
    );
  }
}
