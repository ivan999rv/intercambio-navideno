enum GroupRole { owner, admin, member }

extension GroupRoleLabels on GroupRole {
  bool get canManage => this != GroupRole.member;
  String get label => switch (this) {
    GroupRole.owner => 'Propietario',
    GroupRole.admin => 'Administrador',
    GroupRole.member => 'Integrante',
  };
}

class FamilyGroup {
  const FamilyGroup(this.id, this.name, this.description, {this.ownerUid});

  final String id;
  final String name;
  final String description;
  final String? ownerUid;
}

class GroupMember {
  const GroupMember(
    this.uid,
    this.displayName,
    this.role, {
    this.canRevealDraw = false,
  });

  final String uid;
  final String displayName;
  final GroupRole role;
  final bool canRevealDraw;
}

typedef GroupAccess = ({GroupRole role, bool canRevealDraw});

class GroupDetails {
  const GroupDetails(this.group, this.members, this.role);

  final FamilyGroup group;
  final List<GroupMember> members;
  final GroupRole role;
}
