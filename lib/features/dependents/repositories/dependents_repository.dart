import '../../profiles/personal_details.dart';
import '../models/dependent_profile.dart';

abstract interface class DependentsRepository {
  Future<List<DependentProfile>> listDependents(String uid);
  Future<void> createDependent(
    String uid,
    String name,
    int? age, {
    bool? shareAge,
  });

  Future<PersonalDetails> loadDependentDetails(String uid, String id);

  /// Returns false if the profile was saved but a group needs synchronization.
  Future<bool> editDependent(
    String uid,
    DependentProfile original,
    String name,
    int? age, {
    required ProfileChanges changes,
  });
  Future<void> deactivateDependent(String uid, String id);

  Future<Set<String>> linkedGroups(String uid, String id);
  Future<void> linkDependent(String uid, String id, String groupId);
  Future<void> synchronizeDependent(String uid, String id);
  Future<List<LinkedParticipant>> listGroupParticipants(String groupId);
}

abstract interface class LiveDependentsRepository {
  Stream<List<DependentProfile>> watchDependents(String uid);
}
