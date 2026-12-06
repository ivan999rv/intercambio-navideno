import '../models/draw_restriction.dart';
import '../models/exchange_participation.dart';

abstract interface class ExchangeParticipationRepository {
  Future<ExchangeRoster> loadRoster(String groupId, String exchangeId);

  Future<Set<DrawRestriction>> listRestrictions(
    String groupId,
    String exchangeId,
  );
  Future<void> addRestrictions(
    String groupId,
    String exchangeId,
    Set<DrawRestriction> restrictions,
  );
  Future<void> removeRestriction(
    String groupId,
    String exchangeId,
    DrawRestriction restriction,
  );
  Future<void> replaceRestrictions(
    String groupId,
    String exchangeId, {
    required Set<DrawRestriction> remove,
    required Set<DrawRestriction> add,
  });

  Future<void> saveSelection(
    String groupId,
    String exchangeId, {
    required Set<String> add,
    required Set<String> remove,
  });

  Future<GiftPreferences> loadPreferences(
    String groupId,
    String exchangeId,
    String participantId,
  );

  Future<void> savePreferences(
    String groupId,
    String exchangeId,
    String participantId,
    GiftPreferences preferences,
  );
}
