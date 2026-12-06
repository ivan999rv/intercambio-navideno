import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import '../../shared/widgets/workspace_widgets.dart';
import '../dependents/models/dependent_profile.dart';
import 'personal_details.dart';
import 'profile_avatar_badge.dart';

const profileColors = {
  '#961F2C': 'Rojo',
  '#C6A15B': 'Dorado',
  '#24579A': 'Azul',
  '#35634D': 'Verde',
  '#774D84': 'Morado',
  '#ED85AB': 'Rosa',
  '#F6A046': 'Naranja',
  '#F8DB80': 'Amarillo',
  '#FFFFFF': 'Blanco',
  '#302A28': 'Negro',
};

Color colorFromHex(String hex) =>
    Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

class ProfileSectionPage extends StatefulWidget {
  const ProfileSectionPage({
    required this.section,
    required this.details,
    required this.name,
    required this.dependent,
    required this.save,
    this.dependentAge,
    this.photoUrl,
    super.key,
  }) : profile = null,
       saveDependent = null;

  const ProfileSectionPage.forDependent({
    required DependentProfile this.profile,
    required this.details,
    required Future<String> Function(String, int?, ProfileChanges)
    this.saveDependent,
    super.key,
  }) : section = null,
       name = '',
       photoUrl = null,
       dependent = true,
       dependentAge = null,
       save = null;

  final ProfileSection? section;
  final PersonalDetails details;
  final String name;
  final bool dependent;
  final int? dependentAge;
  final String? photoUrl;
  final Future<void> Function(ProfileChanges)? save;
  final DependentProfile? profile;
  final Future<String> Function(String, int?, ProfileChanges)? saveDependent;

  @override
  State<ProfileSectionPage> createState() => _ProfileSectionPageState();
}

class _ProfileSectionPageState extends State<ProfileSectionPage>
    with WorkspaceAction<ProfileSectionPage> {
  final _form = GlobalKey<FormState>();
  bool get _complete => widget.profile != null;
  int? get _originalAge => widget.profile?.age ?? widget.dependentAge;
  bool get _externalAge => widget.dependent && !_complete;
  late final _fields = _complete
      ? ProfileField.values
      : ProfileField.values.where((field) => field.section == widget.section);
  final _identity = ExpansibleController();
  final _sizes = ExpansibleController();
  late final _name = TextEditingController(text: widget.profile?.displayName);
  static const _choices = {
    ProfileField.avatar,
    ProfileField.colors,
    ProfileField.shoeSystem,
  };
  late final _text = {
    for (final field in _fields)
      if (!_choices.contains(field) &&
          !(_externalAge && field == ProfileField.age))
        field: TextEditingController(
          text: _complete && field == ProfileField.age
              ? _originalAge?.toString()
              : widget.details.text(field),
        ),
  };
  final _visibility = <ProfileField, bool>{};
  late ProfileAvatar _avatar = widget.details.avatar;
  late bool _avatarSelected = widget.details.values.containsKey(
    ProfileField.avatar,
  );
  late final _colors = widget.details
      .text(ProfileField.colors)
      .split(',')
      .where((color) => RegExp(r'^#[0-9A-F]{6}$').hasMatch(color))
      .toSet();
  late String? _shoeSystem =
      shoeSystems.contains(widget.details.text(ProfileField.shoeSystem))
      ? widget.details.text(ProfileField.shoeSystem)
      : null;
  bool _dirty = false;
  bool _confirming = false;

  void _change(VoidCallback change) => setState(() {
    change();
    _dirty = true;
  });

  @override
  void dispose() {
    _identity.dispose();
    _sizes.dispose();
    if (_complete) _name.dispose();
    for (final controller in _text.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _discard() async {
    if (!_dirty || busy || _confirming) return;
    _confirming = true;
    final discard = await confirmDiscardChanges(context);
    _confirming = false;
    if (mounted && discard) Navigator.of(context).pop();
  }

  Object? _value(ProfileField field) => switch (field) {
    ProfileField.avatar => _avatarSelected ? _avatar.name : null,
    ProfileField.colors => _colors.isEmpty ? null : _colors.join(','),
    ProfileField.shoeSystem =>
      _text[ProfileField.shoeSize]?.text.trim().isNotEmpty == true
          ? _shoeSystem
          : null,
    ProfileField.age when _externalAge => widget.dependentAge,
    ProfileField.age => int.tryParse(_text[field]!.text.trim()),
    _ => switch (_text[field]?.text.trim()) {
      '' => null,
      final value => value,
    },
  };

  Future<void> _save() => act(() async {
    if (!_form.currentState!.validate()) {
      if (_complete) {
        if (DependentProfile.validateName(_name.text) != null ||
            DependentProfile.validateAge(_text[ProfileField.age]!.text) !=
                null) {
          _identity.expand();
        }
        if (_value(ProfileField.shoeSize) != null && _shoeSystem == null) {
          _sizes.expand();
        }
        setState(() {
          failure = 'Revisa los campos marcados antes de guardar.';
        });
      }
      return;
    }
    final values = <ProfileField, Object?>{
      for (final field in _fields)
        if (!(widget.dependent && field == ProfileField.age) &&
            _value(field) != widget.details.values[field])
          field: _value(field),
    };
    if (_complete &&
        (values.containsKey(ProfileField.shoeSize) ||
            values.containsKey(ProfileField.shoeSystem))) {
      values[ProfileField.shoeSize] = _value(ProfileField.shoeSize);
      values[ProfileField.shoeSystem] = _value(ProfileField.shoeSystem);
    }
    final changes = (values: values, visibility: {..._visibility});
    final result = _complete
        ? await widget.saveDependent!(
            _name.text,
            _value(ProfileField.age) as int?,
            changes,
          )
        : await widget.save!(changes).then((_) => true);
    if (mounted) Navigator.of(context).pop(result);
  });

  String _label(ProfileField field) => _complete && field == ProfileField.about
      ? 'Descripción personal'
      : field.label;

  Widget _visibilitySwitch(ProfileField field) {
    final valid =
        field.canShare(_value(field), shoeMeasure: _shoeSystem) &&
        (!_complete ||
            field != ProfileField.age ||
            DependentProfile.validateAge(_text[field]!.text) == null);
    final automatic = widget.details.sharesInEditor(
      field,
      hadExternalValue:
          widget.dependent && field == ProfileField.age && _originalAge != null,
    );
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: valid && (_visibility[field] ?? automatic),
      onChanged: busy || !valid
          ? null
          : (value) => _change(() => _visibility[field] = value),
      title: Text('Compartir ${_label(field).toLowerCase()}'),
    );
  }

  Widget _entry(ProfileField field) => switch (field) {
    ProfileField.avatar => _avatarOptions(),
    ProfileField.colors => _colorOptions(),
    ProfileField.shoeSystem => DropdownButtonFormField<String>(
      initialValue: _shoeSystem,
      decoration: const InputDecoration(),
      isExpanded: true,
      onChanged: busy ? null : (value) => _change(() => _shoeSystem = value),
      items: [
        for (final system in shoeSystems)
          DropdownMenuItem(value: system, child: Text(system)),
      ],
      validator: (value) =>
          _text[ProfileField.shoeSize]!.text.trim().isNotEmpty && value == null
          ? 'Elige un sistema de medida.'
          : null,
    ),
    ProfileField.age when _externalAge => Text(switch (widget.dependentAge) {
      final int age => 'Edad: $age años. Puedes cambiarla en Datos del perfil.',
      null => 'Puedes indicar la edad en Datos del perfil.',
    }),
    _ => TextFormField(
      key: ValueKey(field),
      enabled: !busy,
      controller: _text[field]!,
      decoration: const InputDecoration(),
      maxLength: field == ProfileField.age ? 3 : field.limit,
      keyboardType: field == ProfileField.age
          ? TextInputType.number
          : TextInputType.text,
      maxLines: field != ProfileField.age && field.limit == 500 ? 3 : 1,
      validator: field == ProfileField.age
          ? DependentProfile.validateAge
          : null,
      onChanged: (_) => _change(() {}),
    ),
  };

  Widget _avatarOptions() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ProfileAvatarBadge(
        name: _complete ? _name.text : widget.name,
        avatar: _avatar,
        photoUrl: widget.photoUrl,
        size: 64,
      ),
      const SizedBox(height: TocoSpace.md),
      Wrap(
        spacing: TocoSpace.sm,
        runSpacing: TocoSpace.sm,
        children: [
          for (final avatar in ProfileAvatar.values)
            if (avatar != ProfileAvatar.google ||
                (!widget.dependent &&
                    PersonalDetails.googlePhoto(widget.photoUrl) != null))
              ChoiceChip(
                label: Text(avatar.label),
                selected: _avatar == avatar,
                onSelected: busy
                    ? null
                    : (_) => _change(() {
                        _avatar = avatar;
                        _avatarSelected = true;
                      }),
              ),
        ],
      ),
      if (_avatar == ProfileAvatar.google)
        const Padding(
          padding: EdgeInsets.only(top: TocoSpace.sm),
          child: Text(
            'La foto de Google se usa en tu perfil. Si compartes el avatar, se mostrarán tus iniciales.',
          ),
        ),
    ],
  );

  Widget _colorOptions() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Colores favoritos · elige hasta seis'),
      const SizedBox(height: TocoSpace.sm),
      Wrap(
        spacing: TocoSpace.sm,
        runSpacing: TocoSpace.sm,
        children: [
          for (final entry in {
            ...profileColors,
            for (final color in _colors)
              if (!profileColors.containsKey(color)) color: color,
          }.entries)
            FilterChip(
              avatar: CircleAvatar(backgroundColor: colorFromHex(entry.key)),
              label: Text(entry.value),
              selected: _colors.contains(entry.key),
              onSelected:
                  busy || (_colors.length == 6 && !_colors.contains(entry.key))
                  ? null
                  : (selected) => _change(() {
                      if (selected) {
                        _colors.add(entry.key);
                      } else {
                        _colors.remove(entry.key);
                      }
                    }),
            ),
        ],
      ),
    ],
  );

  Widget _fieldCard(ProfileField field) {
    final label = _label(field);
    return WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_text.containsKey(field) || field == ProfileField.shoeSystem) ...[
            ExcludeSemantics(
              child: Text(
                _complete && field == ProfileField.age
                    ? 'Edad (opcional)'
                    : label,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: TocoSpace.sm),
            Semantics(label: label, child: _entry(field)),
          ] else
            _entry(field),
          if (field != ProfileField.shoeSystem) _visibilitySwitch(field),
        ],
      ),
    );
  }

  Widget _dependentSection(ProfileSection section) {
    final identity = section == ProfileSection.identity;
    return WorkspaceCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        title: Text(identity ? 'Datos personales' : section.label),
        controller: switch (section) {
          ProfileSection.identity => _identity,
          ProfileSection.sizes => _sizes,
          _ => null,
        },
        initiallyExpanded: identity,
        maintainState: true,
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        childrenPadding: const EdgeInsets.symmetric(horizontal: TocoSpace.md),
        children: [
          if (identity) ...[
            TextFormField(
              controller: _name,
              enabled: !busy,
              textCapitalization: TextCapitalization.words,
              maxLength: DependentProfile.maxNameLength,
              decoration: workspaceField('Nombre'),
              validator: DependentProfile.validateName,
              onChanged: (_) => _change(() {}),
            ),
            const SizedBox(height: TocoSpace.md),
          ],
          for (final field in _fields)
            if (field.section == section) _fieldCard(field),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !_dirty,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _discard();
    },
    child: WorkspacePage(
      title: _complete
          ? 'Editar perfil de ${widget.profile!.displayName}'
          : widget.section!.label,
      wrapTitle: true,
      maxWidth: 600,
      children: [
        WorkspaceNotice(
          message: _complete
              ? 'Los administradores del intercambio y, tras el sorteo, quien le regala pueden ver los campos que compartas. Puedes marcar cada campo como privado.'
              : 'Los campos compartidos pueden verlos administradores del intercambio y, tras el sorteo, quien te regala. Puedes marcar cualquier campo como privado.',
        ),
        const SizedBox(height: TocoSpace.lg),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_complete)
                ...ProfileSection.values.map(_dependentSection)
              else
                ..._fields.map(_fieldCard),
              WorkspaceNotice(message: failure, busy: busy),
              FilledButton(
                onPressed: busy || !_dirty ? null : _save,
                child: const Text('Guardar cambios'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
