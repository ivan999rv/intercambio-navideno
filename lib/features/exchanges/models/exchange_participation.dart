enum ExchangeParticipantKind { account, linked }

class ExchangeParticipant {
  const ExchangeParticipant({
    required this.sourceId,
    required this.ownerUid,
    required this.displayName,
    required this.kind,
  });

  final String sourceId;
  final String ownerUid;
  final String displayName;
  final ExchangeParticipantKind kind;

  String get id => '${kind.name}_$sourceId';
}

class ExchangeRoster {
  const ExchangeRoster(
    this.eligible,
    this.registeredIds, {
    this.registrationVersions = const {},
  });

  final List<ExchangeParticipant> eligible;
  final Set<String> registeredIds;
  final Map<String, String> registrationVersions;

  Iterable<ExchangeParticipant> get registered =>
      eligible.where((person) => registeredIds.contains(person.id));
}

class GiftPreferences {
  const GiftPreferences({
    this.likes = '',
    this.preferences = '',
    this.ideas = '',
  });

  static const maxLength = 500;
  final String likes;
  final String preferences;
  final String ideas;
}
