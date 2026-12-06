import '../../profiles/personal_details.dart';
import 'exchange_participation.dart';

typedef DrawGiver = ({String id, String name});
typedef RevealedAssignment = ({String giverId, String recipientName});
typedef DrawValidation = ({bool feasible, List<String> blockedNames});
typedef SharedGiftDetails = ({
  GiftPreferences? notes,
  PersonalDetails? profile,
});

class PersonalDrawResult {
  const PersonalDrawResult({
    required this.recipientName,
    required this.deliveryDate,
    this.budgetCents,
    this.notes,
    this.profile,
  });

  final String recipientName;
  final DateTime deliveryDate;
  final int? budgetCents;
  final GiftPreferences? notes;
  final PersonalDetails? profile;
}
