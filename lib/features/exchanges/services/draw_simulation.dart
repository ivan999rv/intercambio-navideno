import 'package:flutter/foundation.dart';

import '../models/draw_restriction.dart';
import '../models/exchange_participation.dart';
import '../models/gift_exchange.dart';
import 'draw_engine.dart';

class DrawPreparation {
  const DrawPreparation(this.exchange, this.roster, this.restrictions);

  final GiftExchange exchange;
  final ExchangeRoster roster;
  final Set<DrawRestriction> restrictions;

  Iterable<DrawRestriction> get applicable => restrictions.where(
    (edge) =>
        roster.registeredIds.contains(edge.giverId) &&
        roster.registeredIds.contains(edge.recipientId),
  );

  bool matches(DrawPreparation other) {
    final next = other.exchange;
    return exchange.id == next.id &&
        exchange.status == next.status &&
        exchange.name == next.name &&
        exchange.description == next.description &&
        exchange.date == next.date &&
        exchange.budgetCents == next.budgetCents &&
        setEquals(roster.registeredIds, other.roster.registeredIds) &&
        mapEquals(
          roster.registrationVersions,
          other.roster.registrationVersions,
        ) &&
        setEquals(restrictions, other.restrictions);
  }
}

enum DrawSimulationResult { feasible, impossible, changed, unavailable, busy }

class DrawSimulation {
  bool _running = false;

  Future<DrawSimulationResult> run(
    DrawPreparation confirmed,
    Future<DrawPreparation> Function() load,
  ) async {
    if (_running) return DrawSimulationResult.busy;
    if (!confirmed.exchange.status.isEditable ||
        confirmed.roster.registeredIds.length < 2 ||
        confirmed.roster.registeredIds.length > DrawEngine.maxParticipants) {
      return DrawSimulationResult.unavailable;
    }
    _running = true;
    try {
      final current = await load();
      if (!confirmed.matches(current)) return DrawSimulationResult.changed;
      final feasible =
          DrawEngine.assign(current.roster.registeredIds, current.applicable) !=
          null;
      if (!current.matches(await load())) return DrawSimulationResult.changed;
      return feasible
          ? DrawSimulationResult.feasible
          : DrawSimulationResult.impossible;
    } finally {
      _running = false;
    }
  }
}
