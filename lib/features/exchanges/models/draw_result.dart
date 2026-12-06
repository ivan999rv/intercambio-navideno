import '../../profiles/personal_details.dart';
import 'exchange_participation.dart';

typedef DrawGiver = ({String id, String name});
typedef RevealedAssignment = ({String giverName, String recipientName});

enum DrawReauthMethod { password, google }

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
