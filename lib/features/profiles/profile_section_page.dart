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
  });

  final ProfileSection section;
  final PersonalDetails details;
  final String name;
  final bool dependent;
  final int? dependentAge;
  final String? photoUrl;
  final Future<void> Function(ProfileChanges) save;

  @override
  State<ProfileSectionPage> createState() => _ProfileSectionPageState();
}

class _ProfileSectionPageState extends State<ProfileSectionPage>
    with WorkspaceAction<ProfileSectionPage> {
  final _form = GlobalKey<FormState>();
  late final _fields = ProfileField.values
      .where((field) => field.section == widget.section)
      .toList();
  static const _choices = {
    ProfileField.avatar,
    ProfileField.colors,
    ProfileField.shoeSystem,
  };
  late final _text = {
    for (final field in _fields)
      if (!_choices.contains(field) &&
          !(widget.dependent && field == ProfileField.age))
        field: TextEditingController(text: widget.details.text(field)),
  };
  late final _sharing = {...widget.details.shared};
  late ProfileAvatar _avatar = widget.details.avatar;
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

  Future<void> _save() => act(() async {
    if (!_form.currentState!.validate()) return;
    final values = <ProfileField, Object?>{
      for (final entry in _text.entries)
        entry.key: switch ((entry.key, entry.value.text.trim())) {
          (_, '') => null,
          (ProfileField.age, final String value) => int.parse(value),
          (_, final String value) => value,
        },
      if (widget.section == ProfileSection.identity &&
          (_avatar != ProfileAvatar.cherry ||
              _sharing.contains(ProfileField.avatar) ||
              widget.details.values.containsKey(ProfileField.avatar)))
        ProfileField.avatar: _avatar.name,
      if (widget.section == ProfileSection.tastes)
        ProfileField.colors: _colors.isEmpty ? null : _colors.join(','),
      if (widget.section == ProfileSection.sizes)
        ProfileField.shoeSystem:
            _text[ProfileField.shoeSize]!.text.trim().isEmpty
            ? null
            : _shoeSystem,
    };
    values.removeWhere((field, value) => widget.details.values[field] == value);
    final visibility = {
      for (final field in _fields)
        if (_sharing.contains(field) != widget.details.shared.contains(field))
          field: _sharing.contains(field),
    };
    await widget.save((values: values, visibility: visibility));
    if (mounted) Navigator.of(context).pop(true);
  });

  Widget _visibility(ProfileField field) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    value: _sharing.contains(field),
    onChanged: busy
        ? null
        : (value) => _change(() {
            if (value) {
              _sharing.add(field);
            } else {
              _sharing.remove(field);
            }
          }),
    title: Text('Compartir ${field.label.toLowerCase()}'),
  );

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
    ProfileField.age when widget.dependent => Text(switch (widget
        .dependentAge) {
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
        name: widget.name,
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
                    : (_) => _change(() => _avatar = avatar),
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

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !_dirty,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _discard();
    },
    child: WorkspacePage(
      title: widget.section.label,
      wrapTitle: true,
      maxWidth: 600,
      children: [
        const WorkspaceNotice(
          message: 'Solo se comparte lo que autorices con quien te regala.',
        ),
        const SizedBox(height: TocoSpace.lg),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final field in _fields)
                WorkspaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_text.containsKey(field) ||
                          field == ProfileField.shoeSystem) ...[
                        ExcludeSemantics(
                          child: Text(
                            field.label,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(height: TocoSpace.sm),
                        Semantics(label: field.label, child: _entry(field)),
                      ] else
                        _entry(field),
                      if (field != ProfileField.shoeSystem) _visibility(field),
                    ],
                  ),
                ),
            ],
          ),
        ),
        WorkspaceNotice(message: failure, busy: busy),
        FilledButton(
          onPressed: busy || !_dirty ? null : _save,
          child: const Text('Guardar cambios'),
        ),
      ],
    ),
  );
}
