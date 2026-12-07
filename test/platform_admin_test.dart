import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intercambio_navideno/app/theme/toco_theme.dart';
import 'package:intercambio_navideno/features/groups/repositories/workspace_repository.dart';
import 'package:intercambio_navideno/features/platform/platform_repository.dart';
import 'package:intercambio_navideno/features/platform/superadmin_page.dart';
import 'package:intercambio_navideno/shared/widgets/workspace_widgets.dart';
import 'package:material_ui/material_ui.dart';

const _uid = 'uid-tutor-de-prueba';
const _email = 'tutor-con-correo-de-prueba-muy-largo@familia-ejemplo.test';
const _identity = {
  'name': 'Tutor Prueba',
  'email': _email,
  'status': 'registered',
};

class _Platform implements PlatformRepository {
  final calls = <(String, Map<String, Object>?)>[];
  Future<Map>? requests;
  Map<String, int> custom = {'participants': 10};

  @override
  Stream<bool> watchAdmin(String uid) => Stream.value(true);

  @override
  Stream<CreationAccess> watchAccess(String uid) =>
      Stream.value(const CreationAccess());

  @override
  Future<String> createGroup(
    String id,
    String name,
    String description,
  ) async => id;

  @override
  Future<Map> action(String action, [Map<String, Object>? options]) async {
    calls.add((action, options));
    switch (action) {
      case 'requests':
        return requests ??
            Future.value({
              'items': [
                {
                  'id': 'request',
                  'uid': _uid,
                  'requester': _identity,
                  'status': 'pending',
                  'reason': 'Un intercambio familiar',
                },
              ],
            });
      case 'users':
        return {
          'items': [
            {
              ..._identity,
              'uid': _uid,
              'authorization': 'once',
              'groups': 1,
              'groupLimit': 3,
              'requestStatus': 'approved',
              'customLimits': custom.length,
            },
          ],
        };
      case 'userPolicy':
        return {
          'authorization': 'once',
          'globalAdmin': false,
          'groups': 1,
          'custom': custom,
          'general': {'groups': 3, 'exchanges': 3, 'participants': 100},
        };
      case 'userLimits':
        for (final entry in (options!['limits'] as Map).entries) {
          if (entry.value == null) {
            custom.remove(entry.key);
          } else {
            custom[entry.key as String] = entry.value as int;
          }
        }
        return {'status': 'saved'};
      default:
        return {
          'users': 2,
          'groups': 1,
          'exchanges': 1,
          'creators': 1,
          'pending': 1,
        };
    }
  }
}

Future<void> _open(
  WidgetTester tester,
  _Platform platform, {
  bool requests = false,
  double width = 390,
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: TocoTheme.light,
      home: SuperadminPage(
        repository: platform,
        uid: 'operator',
        openRequests: requests,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _show(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      150,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _show(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Solicitud con identidad legible, UID secundario y separación de filtros',
    (tester) async {
      await _open(tester, _Platform(), requests: true, width: 320, scale: 2);
      await tester.pumpAndSettle();
      final card = find
          .ancestor(
            of: find.text('Tutor Prueba'),
            matching: find.byType(WorkspaceCard),
          )
          .first;
      final filter = find.widgetWithText(FilterChip, 'Solo pendientes');
      expect(
        tester.getTopLeft(card).dy - tester.getBottomLeft(filter).dy,
        greaterThanOrEqualTo(16),
      );
      expect(find.text(_email), findsOneWidget);
      expect(find.text('Solicitante · $_uid'), findsNothing);
      await _tap(tester, find.text('Datos técnicos'));
      expect(find.text('Solicitante · $_uid'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Panel diferencia carga, error y ausencia de resultados', (
    tester,
  ) async {
    final pending = Completer<Map>();
    final platform = _Platform()..requests = pending.future;
    await _open(tester, platform, requests: true);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    pending.completeError(const WorkspaceFailure('Consulta no disponible.'));
    await tester.pumpAndSettle();
    expect(find.text('Consulta no disponible.'), findsOneWidget);
    platform.requests = Future.value({'items': []});
    await _tap(tester, find.text('Reintentar'));
    expect(find.text('Sin resultados en esta página.'), findsOneWidget);
    expect(find.text('Consulta no disponible.'), findsNothing);
  });

  testWidgets(
    'Guardar límites seleccionados es independiente de la autorización',
    (tester) async {
      final platform = _Platform();
      await _open(tester, platform, width: 320, scale: 2);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Usuarios'));
      await _tap(tester, find.text('Administrar permisos y límites'));
      expect(find.text('Permisos y límites'), findsOneWidget);
      final groups = find.byKey(const ValueKey('limit-groups'));
      await _show(tester, groups);
      await tester.enterText(groups, '4');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Guardar límites personalizados'));
      expect(platform.custom, {'participants': 10});
      await _tap(tester, find.text('Confirmar'));
      expect(platform.custom, {'groups': 4, 'participants': 10});
      expect(
        platform.calls.where((call) => call.$1 == 'userLimits').single.$2,
        {
          'uid': _uid,
          'limits': {'groups': 4},
        },
      );
      expect(
        platform.calls.where(
          (call) => call.$1 == 'grant' || call.$1 == 'revoke',
        ),
        isEmpty,
      );
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      await _show(tester, find.text('Un solo uso'));
      expect(find.text('Un solo uso'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
