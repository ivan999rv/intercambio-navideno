import '../../auth/models/auth_user.dart';
import '../../exchanges/models/gift_exchange.dart';
import '../../invitations/models/group_invitation.dart';
import '../models/family_group.dart';

class WorkspaceFailure implements Exception {
  const WorkspaceFailure(this.message);

  final String message;
}

abstract interface class WorkspaceRepository {
  Future<List<FamilyGroup>> listGroups(String uid);
  Future<GroupDetails> groupDetails(String groupId, String uid);
  Future<String> createGroup(AuthUser user, String name, String description);
  Future<void> editGroup(String groupId, String name, String description);
  Future<void> changeRole(String groupId, String uid, GroupRole role);
  Future<void> leaveGroup(String groupId, String uid);

  Future<List<GroupInvitation>> listInvitations(String groupId);
  Future<GroupInvitation> createInvitation(String groupId, String issuerUid);
  Future<GroupInvitation> checkInvitation(String code);
  Future<void> redeemInvitation(String code, AuthUser user);
  Future<void> revokeInvitation(String code);

  Future<List<GiftExchange>> listExchanges(String groupId, {DateTime? from});
  Future<void> createExchange(
    String groupId,
    String creatorUid,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  );
  Future<void> advanceExchange(String groupId, GiftExchange exchange);
}
