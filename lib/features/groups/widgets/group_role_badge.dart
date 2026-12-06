import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';
import '../../../shared/widgets/toco_feedback.dart';
import '../models/family_group.dart';

class GroupRoleBadge extends StatelessWidget {
  const GroupRoleBadge(
    this.role, {
    this.ownRole = false,
    this.canRevealDraw = false,
    super.key,
  });

  final GroupRole role;
  final bool ownRole, canRevealDraw;

  @override
  Widget build(BuildContext context) {
    final (color, background) = switch (role) {
      GroupRole.owner => (TocoPalette.goldInk, TocoPalette.goldSoft),
      GroupRole.admin => (TocoPalette.cherry, TocoPalette.cherrySoft),
      GroupRole.member => (TocoPalette.success, TocoPalette.successSoft),
    };
    final badge = TocoStatusBadge(
      ownRole ? 'Tu rol: ${role.label}' : role.label,
      color: color,
      background: background,
    );
    if (!ownRole || role != GroupRole.admin || !canRevealDraw) return badge;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: TocoSpace.xs,
      children: [
        badge,
        const Tooltip(
          message: 'Autorizado para consultar asignaciones secretas',
          child: Icon(
            Icons.visibility_outlined,
            size: 18,
            color: TocoPalette.cherry,
          ),
        ),
      ],
    );
  }
}
