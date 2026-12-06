enum ExchangeParticipantKind { account, linked }

class ExchangeParticipant {
  const ExchangeParticipant({
    required this.sourceId,
    required this.ownerUid,
    required this.displayName,
    required this.kind,
    this.guardianName,
  });

  final String sourceId;
  final String ownerUid;
  final String displayName;
  final ExchangeParticipantKind kind;
  final String? guardianName;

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

enum GiftField {
  likes('Gustos'),
  preferences('Preferencias'),
  ideas('Ideas de regalos'),
  wishlist('Lista de deseos'),
  avoid('Regalos que prefiere no recibir');

  const GiftField(this.label);
  final String label;
}

class GiftPreferences {
  const GiftPreferences({
    this.likes,
    this.preferences,
    this.ideas,
    this.wishlist,
    this.avoid,
    this.shared = const {},
    this.version,
  });

  factory GiftPreferences.fromMap(
    Map<Object?, Object?> data, {
    String? version,
  }) {
    final shared = data['shared'];
    return GiftPreferences(
      likes: data['likes'] as String?,
      preferences: data['preferences'] as String?,
      ideas: data['ideas'] as String?,
      wishlist: data['wishlist'] as String?,
      avoid: data['avoid'] as String?,
      version: version,
      shared: {
        for (final field in GiftField.values)
          if (shared is List
              ? shared.contains(field.name)
              : data.containsKey(field.name))
            field,
      },
    );
  }

  static const maxLength = 500;
  final String? likes, preferences, ideas, wishlist, avoid;
  final Set<GiftField> shared;
  final String? version;

  String? value(GiftField field) => switch (field) {
    GiftField.likes => likes,
    GiftField.preferences => preferences,
    GiftField.ideas => ideas,
    GiftField.wishlist => wishlist,
    GiftField.avoid => avoid,
  };
}
