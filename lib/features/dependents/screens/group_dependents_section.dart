import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_layout.dart';
import '../../../shared/widgets/workspace_widgets.dart';
import '../../groups/models/family_group.dart';
import '../../profiles/personal_details.dart';
import '../../profiles/profile_avatar_badge.dart';
import '../models/dependent_profile.dart';

class GroupRoster extends StatelessWidget {
  const GroupRoster({
    required this.members,
    required this.linked,
    required this.memberAction,
    super.key,
  });

  final Iterable<GroupMember> members;
  final Iterable<LinkedParticipant> linked;
  final Widget? Function(GroupMember) memberAction;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: TocoPalette.muted);
    final names = {
      for (final member in members) member.uid: member.displayName,
    };
    final rows = [
      for (final member in members)
        TocoItemHeading(
          leading: ProfileAvatarBadge(name: member.displayName, size: 40),
          title: member.displayName,
          subtitle: Text(member.role.label, style: muted),
          trailing: memberAction(member),
        ),
      for (final person in linked)
        TocoItemHeading(
          leading: ProfileAvatarBadge(
            name: person.displayName,
            avatar: ProfileAvatar.gold,
            size: 40,
          ),
          title: person.displayName,
          subtitle: Text(
            'Persona a cargo de ${names[person.guardianUid]}',
            style: muted,
          ),
        ),
    ];
    return WorkspaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0)
              const Divider(
                height: 1,
                indent: TocoSpace.lg,
                endIndent: TocoSpace.lg,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TocoSpace.lg,
                vertical: TocoSpace.md,
              ),
              child: row,
            ),
          ],
        ],
      ),
    );
  }
}
