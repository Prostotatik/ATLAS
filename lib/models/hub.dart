import 'traffic_light.dart';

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
  bool isOnline;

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
    this.isOnline = false,
  }) : name = name ?? 'Hub $id';

  int get cameraCount => 1;
  int get trafficLightCount => trafficLights.length;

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
        'isOnline': isOnline,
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
        isOnline: json['isOnline'] ?? false,
      );
}
