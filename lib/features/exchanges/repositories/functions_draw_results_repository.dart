import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/services/workspace_callable.dart';
import '../../groups/repositories/workspace_repository.dart';
import '../../profiles/personal_details.dart';
import '../models/draw_result.dart';
import '../models/exchange_participation.dart';
import 'draw_results_repository.dart';

class FunctionsDrawResultsRepository implements DrawResultsRepository {
  const FunctionsDrawResultsRepository(this._functions, this._auth);

  final FirebaseFunctions _functions;
  final FirebaseAuth _auth;

  Future<Map> _call(
    String name,
    String groupId,
    String exchangeId, [
    Map<String, Object> extra = const {},
  ]) => callWorkspace(_functions, _auth, name, {
    'groupId': groupId,
    'exchangeId': exchangeId,
    ...extra,
  });

  @override
  Future<DrawValidation> validate(String groupId, String exchangeId) async {
    final data = await _call('checkDraw', groupId, exchangeId);
    return (
      feasible: data['feasible'] as bool,
      blockedNames: (data['blockedNames'] as List).cast<String>(),
    );
  }

  SharedGiftDetails _details(Map data) {
    final notes = data['notes'] as Map?;
    return (
      notes: notes == null ? null : GiftPreferences.fromMap(notes),
      profile: data['profile'] is Map
          ? PersonalDetails.fromMap({'values': data['profile']})
          : null,
    );
  }

  @override
  Future<SharedGiftDetails> participantPreferences(
    String groupId,
    String exchangeId,
    String participantId,
  ) async => _details(
    await _call('getParticipantPreferences', groupId, exchangeId, {
      'giverId': participantId,
    }),
  );

  @override
  Future<void> finalize(String groupId, String exchangeId) async {
    final data = await _call('finalizeDraw', groupId, exchangeId);
    if (data['status'] != 'drawn') {
      throw const WorkspaceFailure('El servicio no confirmó el sorteo.');
    }
  }

  @override
  Future<List<DrawGiver>> myGifts(String groupId, String exchangeId) async {
    final data = await _call('getMyDrawGifts', groupId, exchangeId);
    return (data['gifts'] as List)
        .cast<Map>()
        .map((row) => (id: row['id'] as String, name: row['name'] as String))
        .toList();
  }

  @override
  Future<PersonalDrawResult> personalResult(
    String groupId,
    String exchangeId,
    String giverId, {
    bool includeProfile = false,
  }) async {
    final data = await _call('getMyDrawResult', groupId, exchangeId, {
      'giverId': giverId,
      if (includeProfile) 'includeProfile': true,
    });
    final details = _details(data);
    return PersonalDrawResult(
      recipientName: data['recipientName'] as String,
      deliveryDate: DateTime.fromMillisecondsSinceEpoch(
        (data['deliveryDate'] as num).toInt(),
        isUtc: true,
      ),
      budgetCents: (data['budgetCents'] as num?)?.toInt(),
      notes: details.notes,
      profile: details.profile,
    );
  }

  @override
  Future<List<DrawGiver>> givers(String groupId, String exchangeId) async {
    final data = await _call('getDrawGivers', groupId, exchangeId);
    return (data['givers'] as List)
        .cast<Map>()
        .map((row) => (id: row['id'] as String, name: row['name'] as String))
        .toList();
  }

  @override
  Future<RevealedAssignment> reveal(
    String groupId,
    String exchangeId, {
    required String giverId,
  }) async {
    final data = await _call('revealDraw', groupId, exchangeId, {
      'giverId': giverId,
    });
    return (
      giverId: data['giverId'] as String,
      recipientName: data['recipientName'] as String,
    );
  }
}
