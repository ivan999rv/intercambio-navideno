import '../models/draw_result.dart';

abstract interface class DrawResultsRepository {
  Future<void> finalize(String groupId, String exchangeId);
  Future<DrawValidation> validate(String groupId, String exchangeId);
  Future<List<DrawGiver>> myGifts(String groupId, String exchangeId);
  Future<PersonalDrawResult> personalResult(
    String groupId,
    String exchangeId,
    String giverId, {
    bool includeProfile = false,
  });
  Future<List<DrawGiver>> givers(String groupId, String exchangeId);
  Future<SharedGiftDetails> participantPreferences(
    String groupId,
    String exchangeId,
    String participantId,
  );
  Future<RevealedAssignment> reveal(
    String groupId,
    String exchangeId, {
    required String giverId,
  });
}
