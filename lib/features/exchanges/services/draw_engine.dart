import 'dart:math';

import '../models/draw_restriction.dart';

abstract final class DrawEngine {
  static const maxParticipants = 100;

  /// Finds a complete matching, or returns null when none exists.
  static Map<String, String>? assign(
    Iterable<String> ids,
    Iterable<DrawRestriction> restrictions,
  ) {
    final givers = ids.toList();
    final participants = givers.toSet();
    if (givers.length != participants.length || participants.contains('')) {
      throw ArgumentError('Los identificadores deben ser únicos y no vacíos.');
    }
    if (givers.length > maxParticipants) {
      throw ArgumentError(
        'El límite del motor es de $maxParticipants participantes.',
      );
    }
    final blocked = <String, Set<String>>{};
    for (final restriction in restrictions) {
      if (!participants.contains(restriction.giverId) ||
          !participants.contains(restriction.recipientId) ||
          restriction.giverId == restriction.recipientId) {
        throw ArgumentError(
          'La restricción debe relacionar participantes distintos del intercambio.',
        );
      }
      blocked
          .putIfAbsent(restriction.giverId, () => {})
          .add(restriction.recipientId);
    }
    if (givers.length < 2) return null;

    final random = Random.secure();
    givers.shuffle(random);
    final candidates = {
      for (final giver in givers)
        giver:
            givers
                .where(
                  (recipient) =>
                      recipient != giver &&
                      blocked[giver]?.contains(recipient) != true,
                )
                .toList()
              ..shuffle(random),
    };
    final giverByRecipient = <String, String>{};

    // Following occupied edges can free a recipient without losing a match.
    bool augment(String giver, Set<String> visited) {
      for (final recipient in candidates[giver]!) {
        if (!visited.add(recipient)) continue;
        final previous = giverByRecipient[recipient];
        if (previous == null || augment(previous, visited)) {
          giverByRecipient[recipient] = giver;
          return true;
        }
      }
      return false;
    }

    for (final giver in givers) {
      if (!augment(giver, {})) return null;
    }
    return Map.unmodifiable({
      for (final entry in giverByRecipient.entries) entry.value: entry.key,
    });
  }
}
