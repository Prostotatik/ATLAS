import 'traffic_light.dart';
import 'traffic_link.dart';

enum HubControlMode { ai, auto }

enum HubVisualStatus { noMac, auto, aiConnected, aiNoData }

class Hub {
  final String id;
  String name;
  String macAddress;
  double latitude;
  double longitude;
  int updateIntervalSeconds;
  List<TrafficLight> trafficLights;
  String? lastPhotoBase64;
  String? overlayPhotoBase64;
  DateTime? lastUpdated;
  DateTime? lastPhotoAt;
  bool isOnline;
  HubControlMode controlMode;
  List<TrafficLink> outgoingLinks;

  Hub({
    required this.id,
    String? name,
    this.macAddress = '',
    this.latitude = 3.1390,
    this.longitude = 101.6869,
    this.updateIntervalSeconds = 25,
    this.trafficLights = const [],
    this.lastPhotoBase64,
    this.overlayPhotoBase64,
    this.lastUpdated,
    this.lastPhotoAt,
    this.isOnline = false,
    this.controlMode = HubControlMode.ai,
    this.outgoingLinks = const [],
  }) : name = name ?? 'Hub $id';

  int get cameraCount => 1;
  int get trafficLightCount => trafficLights.length;
  bool get hasMac => macAddress.trim().isNotEmpty;

  HubVisualStatus visualStatus({
    DateTime? now,
    Duration aiTimeout = const Duration(seconds: 120),
  }) {
    if (!hasMac) return HubVisualStatus.noMac;
    if (controlMode == HubControlMode.auto) return HubVisualStatus.auto;
    final current = now ?? DateTime.now();
    if (lastPhotoAt == null) return HubVisualStatus.aiNoData;
    final age = current.difference(lastPhotoAt!);
    return age <= aiTimeout
        ? HubVisualStatus.aiConnected
        : HubVisualStatus.aiNoData;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'macAddress': macAddress,
        'latitude': latitude,
        'longitude': longitude,
        'updateIntervalSeconds': updateIntervalSeconds,
        'trafficLights': trafficLights.map((t) => t.toJson()).toList(),
        'lastPhotoBase64': lastPhotoBase64,
        'overlayPhotoBase64': overlayPhotoBase64,
        'lastUpdated': lastUpdated?.toIso8601String(),
        'lastPhotoAt': lastPhotoAt?.toIso8601String(),
        'isOnline': isOnline,
        'controlMode': controlMode.name,
        'outgoingLinks': outgoingLinks.map((l) => l.toJson()).toList(),
      };

  factory Hub.fromJson(Map<String, dynamic> json) => Hub(
        id: json['id'],
        name: json['name'],
        macAddress: json['macAddress'] ?? '',
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        updateIntervalSeconds:
            (json['updateIntervalSeconds'] as num?)?.toInt() ?? 25,
        trafficLights: (json['trafficLights'] as List?)
                ?.map((t) => TrafficLight.fromJson(t))
                .toList() ??
            [],
        lastPhotoBase64: json['lastPhotoBase64'],
        overlayPhotoBase64: json['overlayPhotoBase64'],
        lastUpdated: json['lastUpdated'] != null
            ? DateTime.parse(json['lastUpdated'])
            : null,
        lastPhotoAt: json['lastPhotoAt'] != null
            ? DateTime.parse(json['lastPhotoAt'])
            : null,
        isOnline: json['isOnline'] ?? false,
        controlMode: HubControlMode.values.byName(
          json['controlMode'] ?? HubControlMode.ai.name,
        ),
        outgoingLinks: (() {
          final raw = json['outgoingLinks'];
          if (raw is! Iterable) return <TrafficLink>[];
          final parsed = <TrafficLink>[];
          for (final entry in raw) {
            if (entry is! Map) continue;
            try {
              parsed.add(
                TrafficLink.fromJson(Map<String, dynamic>.from(entry)),
              );
            } catch (_) {
              // Skip malformed legacy links instead of failing whole hub.
            }
          }
          return parsed;
        })(),
      );
}
