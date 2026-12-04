enum ExchangeStatus {
  draft,
  open,
  closed,
  drawn,
  finished,
  canceled;

  String get label => switch (this) {
    draft => 'Borrador',
    open => 'Inscripciones abiertas',
    closed => 'Inscripciones cerradas',
    drawn => 'Sorteado',
    finished => 'Finalizado',
    canceled => 'Cancelado',
  };

  bool get isEditable => this == draft || this == open || this == closed;

  ExchangeStatus? get next => switch (this) {
    draft => open,
    open => closed,
    _ => null,
  };
}

class GiftExchange {
  const GiftExchange({
    required this.id,
    required this.name,
    required this.description,
    required this.date,
    required this.status,
    this.budgetCents,
  });

  // Exchange dates are calendar days, so the UTC fields must survive time-zone changes.
  static DateTime calendarDay(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  final String id;
  final String name;
  final String description;
  final DateTime date;
  final ExchangeStatus status;
  final int? budgetCents;
}

class UpcomingExchange {
  const UpcomingExchange(this.groupId, this.groupName, this.exchange);

  final String groupId;
  final String groupName;
  final GiftExchange exchange;
}
