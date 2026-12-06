import 'package:material_ui/material_ui.dart';

import '../../app/theme/toco_theme.dart';
import '../../shared/widgets/toco_feedback.dart';
import '../../shared/widgets/workspace_widgets.dart';
import 'personal_details.dart';
import 'personal_profiles_repository.dart';
import 'profile_avatar_badge.dart';
import 'profile_section_page.dart';

class ProfileSections extends StatefulWidget {
  const ProfileSections({
    required this.repository,
    required this.uid,
    required this.name,
    this.dependentId,
    this.dependentAge,
    this.photoUrl,
    this.header,
    super.key,
  });

  final PersonalProfilesRepository repository;
  final String uid;
  final String name;
  final String? dependentId;
  final int? dependentAge;
  final String? photoUrl;
  final Widget Function(PersonalDetails)? header;

  @override
  State<ProfileSections> createState() => _ProfileSectionsState();
}

class _ProfileSectionsState extends State<ProfileSections> {
  late Future<PersonalDetails> _data = _load();

  Future<PersonalDetails> _load() =>
      widget.repository.load(widget.uid, dependentId: widget.dependentId);

  void _reload() {
    final next = _load();
    setState(() {
      _data = next;
    });
  }

  Future<void> _edit(ProfileSection section, PersonalDetails details) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProfileSectionPage(
          section: section,
          details: details,
          name: widget.name,
          dependent: widget.dependentId != null,
          dependentAge: widget.dependentAge,
          photoUrl: widget.photoUrl,
          save: (changes) => widget.repository.save(
            widget.uid,
            changes,
            dependentId: widget.dependentId,
          ),
        ),
      ),
    );
    if (mounted && saved == true) _reload();
  }

  Widget _section(ProfileSection section, PersonalDetails details) {
    final theme = Theme.of(context);
    final icon = switch (section) {
      ProfileSection.identity => Icons.person_outline,
      ProfileSection.tastes => Icons.favorite_outline,
      ProfileSection.sizes => Icons.straighten,
      ProfileSection.gifts => Icons.card_giftcard_outlined,
    };
    final fields = ProfileField.values.where(
      (field) =>
          field.section == section &&
          field != ProfileField.avatar &&
          field != ProfileField.shoeSystem,
    );
    final displayed = {
      for (final field in fields)
        if (details.text(field).isNotEmpty) field: details.text(field),
      if (section == ProfileSection.identity)
        if (widget.dependentAge case final int age)
          ProfileField.age: age.toString(),
    };
    return WorkspaceCard(
      onTap: () => _edit(section, details),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (section == ProfileSection.identity)
                ProfileAvatarBadge(
                  name: widget.name,
                  avatar: details.avatar,
                  photoUrl: widget.photoUrl,
                  size: 44,
                )
              else
                TocoIconBadge(icon: icon),
              const SizedBox(width: TocoSpace.md),
              Expanded(
                child: Text(section.label, style: theme.textTheme.titleMedium),
              ),
              const Icon(Icons.edit_outlined, size: 20),
            ],
          ),
          if (displayed.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: TocoSpace.sm),
              child: Text('Opcional'),
            ),
          for (final entry in displayed.entries)
            Padding(
              padding: const EdgeInsets.only(top: TocoSpace.md),
              child: _ProfileValue(
                field: entry.key,
                value: entry.value,
                shoeSystem: details.text(ProfileField.shoeSystem),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PersonalDetails>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return Column(
          children: [
            if (widget.header case final header?)
              header(const PersonalDetails()),
            const WorkspaceNotice(busy: true),
          ],
        );
      }
      if (snapshot.hasError) {
        return Column(
          children: [
            if (widget.header case final header?)
              header(const PersonalDetails()),
            WorkspaceNotice(
              message: workspaceMessage(snapshot.error!),
              onRetry: _reload,
            ),
          ],
        );
      }
      final details = snapshot.data!;
      final completed = {
        for (final entry in details.values.entries)
          if (entry.value.toString().isNotEmpty) entry.key.section,
        if (widget.dependentAge != null) ProfileSection.identity,
      }.length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.header case final header?) header(details),
          WorkspaceCard(
            tint: TocoPalette.ivory,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Perfil: $completed de ${ProfileSection.values.length} secciones con datos',
                ),
                const SizedBox(height: TocoSpace.sm),
                LinearProgressIndicator(
                  value: completed / ProfileSection.values.length,
                  semanticsLabel: 'Información del perfil completada',
                ),
                const SizedBox(height: TocoSpace.sm),
                const Text(
                  'Completar el perfil es opcional. Solo se comparte lo que autorices con quien te regala.',
                ),
              ],
            ),
          ),
          for (final section in ProfileSection.values)
            _section(section, details),
        ],
      );
    },
  );
}

class _ProfileValue extends StatelessWidget {
  const _ProfileValue({
    required this.field,
    required this.value,
    required this.shoeSystem,
  });

  final ProfileField field;
  final String value;
  final String shoeSystem;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(field.label, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: TocoSpace.xs),
      if (field == ProfileField.colors || field == ProfileField.likes)
        Wrap(
          spacing: TocoSpace.sm,
          runSpacing: TocoSpace.sm,
          children: [
            for (final item
                in value
                    .split(',')
                    .map((item) => item.trim())
                    .where((item) => item.isNotEmpty))
              if (field == ProfileField.colors &&
                  profileColors.containsKey(item))
                Chip(
                  avatar: CircleAvatar(backgroundColor: colorFromHex(item)),
                  label: Text(profileColors[item]!),
                )
              else
                TocoStatusBadge(item),
          ],
        )
      else
        Text(field == ProfileField.shoeSize ? '$value $shoeSystem' : value),
    ],
  );
}
