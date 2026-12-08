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
  const WorkspaceFailure(this.message, {this.code, this.reason});

  final String message;
  final String? code, reason;
}

abstract interface class WorkspaceRepository {
  DependentsRepository? get dependents;
  ExchangeParticipationRepository get participation;
  DrawResultsRepository? get drawResults;
  PersonalProfilesRepository? get personalProfiles;
  InclusionRepository? get inclusion;

  Future<List<FamilyGroup>> listGroups(String uid);
  Future<GroupDetails> groupDetails(String groupId, String uid);
  Stream<GroupAccess?> watchGroupAccess(String groupId, String uid);
  Future<String> createGroup(AuthUser user, String name, String description);
  Future<void> editGroup(String groupId, String name, String description);
  Future<void> changeRole(String groupId, String uid, GroupRole role);
  Future<void> changeDrawPermission(String groupId, String uid, bool granted);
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

abstract interface class LiveWorkspaceRepository {
  Stream<(List<FamilyGroup>, List<UpcomingExchange>)> watchOverview(String uid);
  Stream<List<GiftExchange>> watchExchanges(String groupId);
  Stream<GiftExchange> watchExchange(String groupId, String exchangeId);
  Stream<void> watchGroupChanges(String groupId);
  Stream<void> watchRosterChanges(String groupId, String exchangeId);
  Future<void> deleteExchange(String groupId, String exchangeId);
}

const exchangePageSize = 12;

class ExchangePage<T> {
  const ExchangePage(this.items, this.hasMore);

  final List<T> items;
  final bool hasMore;

  factory ExchangePage.window(List<T> ordered, int visible) => ExchangePage(
    List.unmodifiable(ordered.take(visible)),
    ordered.length > visible,
  );
}

abstract interface class PagedExchangeWorkspace {
  Stream<ExchangePage<GiftExchange>> watchGroupExchanges(
    String groupId,
    int visible,
  );
  Stream<ExchangePage<UpcomingExchange>> watchExchangeHistory(
    String uid,
    int visible,
  );
}
