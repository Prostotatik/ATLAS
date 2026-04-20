enum NotificationSeverity { info, warning, critical }

class NotificationItem {
  final String id;
  final String title;
  final String message;
  final DateTime timestamp;
  final NotificationSeverity severity;
  bool isRead;

  NotificationItem({
    required this.id,
    required this.title,
    required this.message,
    required this.timestamp,
    this.severity = NotificationSeverity.info,
    this.isRead = false,
  });
}
