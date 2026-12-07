enum InclusionStatus {
  pending('Pendiente de autorización'),
  accepted('Incorporación autorizada'),
  rejected('Solicitud rechazada'),
  canceled('Solicitud cancelada');

  const InclusionStatus(this.label);
  final String label;
}

enum InclusionAction { submit, remind, cancel, approve, reject }

class InclusionRequest {
  const InclusionRequest({
    required this.id,
    required this.groupName,
    required this.requesterName,
    required this.dependentName,
    required this.status,
    required this.requestedAt,
    required this.reminderCount,
    this.lastReminderAt,
    this.resolvedAt,
    this.reason,
  });

  final String id, groupName, requesterName, dependentName;
  final InclusionStatus status;
  final DateTime requestedAt;
  final int reminderCount;
  final DateTime? lastReminderAt, resolvedAt;
  final String? reason;

  static const interval = Duration(hours: 24);
  DateTime get nextReminder => (lastReminderAt ?? requestedAt).add(interval);
  DateTime? get nextRequest =>
      status == InclusionStatus.rejected ? resolvedAt?.add(interval) : null;
}

enum NotificationType {
  requested,
  reminded,
  accepted,
  rejected,
  canceled,
  drawAvailable,
  creationRequested,
  creationApproved,
  creationRejected,
  creationGranted,
  creationRevoked;

  String get title => switch (this) {
    requested => 'Nueva solicitud',
    reminded => 'Recordatorio de incorporación',
    accepted => 'Incorporación autorizada',
    rejected => 'Solicitud rechazada',
    canceled => 'Solicitud cancelada',
    drawAvailable => '¡Tu intercambio ya tiene una sorpresa para ti!',
    creationRequested => 'Nueva solicitud para crear grupos',
    creationApproved => 'Solicitud para crear grupos aprobada',
    creationRejected => 'Solicitud para crear grupos rechazada',
    creationGranted => 'Puedes crear grupos',
    creationRevoked => 'Autorización para crear grupos retirada',
  };

  bool get platformNotice => index >= creationRequested.index;
}

class TocoNotification {
  const TocoNotification({
    required this.id,
    required this.type,
    required this.groupId,
    required this.groupName,
    this.requestId,
    this.dependentName,
    this.requesterName,
    this.exchangeId,
    this.exchangeName,
    required this.createdAt,
    required this.administrative,
    this.reason,
  });

  final String id, groupId, groupName;
  final String? requestId,
      dependentName,
      requesterName,
      exchangeId,
      exchangeName;
  final DateTime createdAt;
  final NotificationType type;
  final bool administrative;
  final String? reason;
}

class NotificationInbox {
  const NotificationInbox(this.events, this.readIds, this.pendingGroups);

  final List<TocoNotification> events;
  final Set<String> readIds;
  final Map<String, int> pendingGroups;

  Iterable<String> get unreadIds =>
      events.map((event) => event.id).where((id) => !readIds.contains(id));
  int get pendingCount =>
      pendingGroups.values.fold(0, (sum, count) => sum + count);
}

abstract interface class InclusionRepository {
  Stream<List<InclusionRequest>> watchMine(
    String groupId,
    String uid,
    String dependentId,
  );
  Stream<List<InclusionRequest>> watchPending(String groupId);
  Stream<InclusionRequest?> watchRequest(String groupId, String requestId);
  Stream<bool> watchManager(String groupId, String uid);
  Stream<bool> watchLinked(String groupId, String uid, String dependentId);
  Stream<NotificationInbox> watchInbox(String uid);
  Future<void> markRead(String uid, Iterable<String> eventIds);
  Future<InclusionStatus> act(
    String groupId,
    String subjectId,
    InclusionAction action, {
    String? reason,
  });
}
