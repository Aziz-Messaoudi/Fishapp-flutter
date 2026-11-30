class AlertItem {
  final String id;
  final String level; // "WARNING", "CRITICAL"
  final String message;
  final DateTime sentAt;
  DateTime? acknowledgedAt;
  String? acknowledgedBy;
  String? realCause;

  AlertItem({
    required this.id,
    required this.level,
    required this.message,
    required this.sentAt,
  });

  bool get isAcknowledged => acknowledgedAt != null;
}
