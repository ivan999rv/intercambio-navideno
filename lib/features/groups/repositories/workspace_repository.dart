import '../../auth/models/auth_user.dart';
import '../../dependents/repositories/dependents_repository.dart';
import '../../exchanges/models/gift_exchange.dart';
import '../../exchanges/repositories/draw_results_repository.dart';
import '../../exchanges/repositories/exchange_participation_repository.dart';
import '../../invitations/models/group_invitation.dart';
import '../../inclusion/inclusion_repository.dart';
import '../../profiles/personal_profiles_repository.dart';
import '../models/family_group.dart';

class WorkspaceFailure implements Exception {
  const WorkspaceFailure(this.message);

  final String message;
}

abstract interface class WorkspaceRepository {
  DependentsRepository? get dependents;
  ExchangeParticipationRepository get participation;
  DrawResultsRepository? get drawResults;
  PersonalProfilesRepository? get personalProfiles;
  InclusionRepository? get inclusion;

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
  Future<GiftExchange> getExchange(String groupId, String exchangeId);
  Future<void> createExchange(
    String groupId,
    String creatorUid,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  );
  Future<void> advanceExchange(String groupId, GiftExchange exchange);
  Future<void> editExchange(
    String groupId,
    String exchangeId,
    String name,
    String description,
    DateTime date,
    int? budgetCents,
  );
  Future<void> cancelExchange(String groupId, String exchangeId);
}
