import '../models/user_profile.dart';

abstract interface class ProfileRepository {
  Future<void> ensureProfile(UserProfile profile);
}
