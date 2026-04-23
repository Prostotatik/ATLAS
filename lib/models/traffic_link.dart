class TrafficLink {
  final String id;
  final String fromHubId;
  final String fromTrafficLightId;
  final String toHubId;
  final String toTrafficLightId;
  final DateTime createdAt;

  const TrafficLink({
    required this.id,
    required this.fromHubId,
    required this.fromTrafficLightId,
    required this.toHubId,
    required this.toTrafficLightId,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'fromHubId': fromHubId,
        'fromTrafficLightId': fromTrafficLightId,
        'toHubId': toHubId,
        'toTrafficLightId': toTrafficLightId,
        'createdAt': createdAt.toIso8601String(),
      };

  factory TrafficLink.fromJson(Map<String, dynamic> json) {
    final fromHubId = (json['fromHubId'] ?? '').toString();
    final fromTrafficLightId = (json['fromTrafficLightId'] ?? '').toString();
    final toHubId = (json['toHubId'] ?? '').toString();
    final toTrafficLightId = (json['toTrafficLightId'] ?? '').toString();
    if (fromHubId.isEmpty ||
        fromTrafficLightId.isEmpty ||
        toHubId.isEmpty ||
        toTrafficLightId.isEmpty) {
      throw const FormatException('TrafficLink has missing endpoints');
    }
    final rawId = (json['id'] ?? '').toString().trim();
    final id = rawId.isNotEmpty
        ? rawId
        : '$fromHubId|$fromTrafficLightId|$toHubId|$toTrafficLightId';
    return TrafficLink(
      id: id,
      fromHubId: fromHubId,
      fromTrafficLightId: fromTrafficLightId,
      toHubId: toHubId,
      toTrafficLightId: toTrafficLightId,
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}
