import '../models/draw_result.dart';

abstract interface class DrawResultsRepository {
  Future<void> finalize(String groupId, String exchangeId);
  Future<List<DrawGiver>> myGifts(String groupId, String exchangeId);
  Future<PersonalDrawResult> personalResult(
    String groupId,
    String exchangeId,
    String giverId, {
    bool includeProfile = false,
  });
  Future<List<DrawGiver>> givers(String groupId, String exchangeId);
  Future<List<RevealedAssignment>> reveal(
    String groupId,
    String exchangeId, {
    required String giverId,
  });

  Set<DrawReauthMethod> get reauthMethods;
  Future<bool> confirmOnDevice();
  Future<void> reauthenticate(DrawReauthMethod method, {String? password});
}
