import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/features/exchanges/models/draw_restriction.dart';
import 'package:intercambio_navideno/features/exchanges/models/exchange_participation.dart';
import 'package:intercambio_navideno/features/exchanges/models/gift_exchange.dart';
import 'package:intercambio_navideno/features/exchanges/services/draw_engine.dart';
import 'package:intercambio_navideno/features/exchanges/services/draw_simulation.dart';

DrawRestriction _edge(String giver, String recipient) =>
    (giverId: giver, recipientId: recipient);

DrawPreparation _setup({
  ExchangeStatus status = ExchangeStatus.closed,
  String version = 'primera alta',
  Set<DrawRestriction> restrictions = const {},
}) => DrawPreparation(
  GiftExchange(
    id: 'intercambio',
    name: 'Regalos',
    description: '',
    date: DateTime.utc(2027, 12, 24),
    status: status,
  ),
  ExchangeRoster(
    const [],
    {'account_administrador', 'linked_persona'},
    registrationVersions: {'linked_persona': version},
  ),
  restrictions,
);

void main() {
  for (final size in [2, 3, 4, 10, DrawEngine.maxParticipants]) {
    test('produce una biyección válida con $size participantes', () {
      final participants = List.generate(size, (i) => 'persona-$i');
      final restrictions = {
        if (size > 2) _edge(participants.first, participants[1]),
      };
      final matches = DrawEngine.assign(participants, restrictions)!;
      expect(matches.keys.toSet(), participants.toSet());
      expect(matches.values.toSet(), participants.toSet());
      for (final entry in matches.entries) {
        expect(entry.key, isNot(entry.value));
        expect(restrictions, isNot(contains(_edge(entry.key, entry.value))));
      }
    });
  }

  test('la dirección bloqueada no impide la dirección inversa', () {
    final matches = DrawEngine.assign(
      ['account_admin', 'account_ana', 'linked_ana_persona'],
      {_edge('account_admin', 'account_ana')},
    )!;
    expect(matches, {
      'account_admin': 'linked_ana_persona',
      'linked_ana_persona': 'account_ana',
      'account_ana': 'account_admin',
    });
  });

  test(
    'respeta restricciones bidireccionales y admite ciclos independientes',
    () {
      const people = ['a', 'b', 'c', 'd'];
      const valid = {'a': 'b', 'b': 'a', 'c': 'd', 'd': 'c'};
      final blocked = {
        for (final a in people)
          for (final b in people)
            if (a != b && valid[a] != b) _edge(a, b),
      };
      expect(DrawEngine.assign(people, blocked), valid);
    },
  );

  test('detecta imposibilidad aunque cada persona tenga alguna opción', () {
    expect(
      DrawEngine.assign(
        ['a', 'b', 'c'],
        {_edge('a', 'c'), _edge('b', 'c'), _edge('c', 'b')},
      ),
      isNull,
    );
    expect(DrawEngine.assign(['a', 'b'], {_edge('a', 'b')}), isNull);
  });

  test('valida identidades, restricciones y límite del motor', () {
    expect(DrawEngine.assign(['a'], {}), isNull);
    expect(() => DrawEngine.assign(['a', 'a'], {}), throwsArgumentError);
    expect(
      () => DrawEngine.assign(['a', 'b'], {_edge('a', 'ajeno')}),
      throwsArgumentError,
    );
    expect(
      () => DrawEngine.assign(['a', 'b'], {_edge('a', 'a')}),
      throwsArgumentError,
    );
    expect(
      () => DrawEngine.assign(
        List.generate(DrawEngine.maxParticipants + 1, (i) => '$i'),
        {},
      ),
      throwsArgumentError,
    );
    expect(_edge('a~b', 'c').documentId, isNot(_edge('a', 'b~c').documentId));
    expect(_edge('a~b', 'c').documentId, isNot(_edge('a%7Eb', 'c').documentId));
  });

  test('bloquea el doble envío durante confirmación de datos', () async {
    final preparation = _setup();
    final pending = Completer<DrawPreparation>();
    final simulation = DrawSimulation();
    final first = simulation.run(preparation, () => pending.future);
    expect(
      await simulation.run(preparation, () => pending.future),
      DrawSimulationResult.busy,
    );
    pending.complete(preparation);
    expect(await first, DrawSimulationResult.feasible);
  });

  test(
    'descarta el resultado si cambia una inscripción durante el cálculo',
    () async {
      final preparation = _setup();
      final simulation = DrawSimulation();
      var loads = 0;
      final outcome = await simulation.run(
        preparation,
        () async => ++loads == 1 ? preparation : _setup(version: 'alta nueva'),
      );
      expect(outcome, DrawSimulationResult.changed);
      expect(loads, 2);
    },
  );

  test(
    'los cambios de restricciones invalidan la confirmación anterior',
    () async {
      final result = await DrawSimulation().run(
        _setup(),
        () async => _setup(
          restrictions: {_edge('account_administrador', 'linked_persona')},
        ),
      );
      expect(result, DrawSimulationResult.changed);
    },
  );

  test('un intercambio cancelado o sorteado no admite simulación', () async {
    for (final status in [
      ExchangeStatus.canceled,
      ExchangeStatus.drawn,
      ExchangeStatus.finished,
    ]) {
      final preparation = _setup(status: status);
      expect(
        await DrawSimulation().run(preparation, () async {
          fail('No debe cargar los datos de un intercambio bloqueado.');
        }),
        DrawSimulationResult.unavailable,
      );
    }
  });
}
