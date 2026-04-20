class VehicleCount {
  final String trafficLightId;
  final int specialVehicles;
  final int regularVehicles;
  final int heavyVehicles;

  const VehicleCount({
    required this.trafficLightId,
    this.specialVehicles = 0,
    this.regularVehicles = 0,
    this.heavyVehicles = 0,
  });

  int get totalVehicles => specialVehicles + regularVehicles + heavyVehicles;

  double get weightedScore =>
      specialVehicles * 10.0 + regularVehicles * 1.0 + heavyVehicles * 2.0;

  factory VehicleCount.fromJson(Map<String, dynamic> json) => VehicleCount(
        trafficLightId: json['trafficLightId'] ?? '',
        specialVehicles: json['specialVehicles'] ?? 0,
        regularVehicles: json['regularVehicles'] ?? 0,
        heavyVehicles: json['heavyVehicles'] ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'trafficLightId': trafficLightId,
        'specialVehicles': specialVehicles,
        'regularVehicles': regularVehicles,
        'heavyVehicles': heavyVehicles,
      };
}

class AnalysisResult {
  final String hubId;
  final List<VehicleCount> vehicleCounts;
  final DateTime timestamp;

  const AnalysisResult({
    required this.hubId,
    required this.vehicleCounts,
    required this.timestamp,
  });

  factory AnalysisResult.fromJson(Map<String, dynamic> json) => AnalysisResult(
        hubId: json['hubId'] ?? '',
        vehicleCounts: (json['vehicleCounts'] as List?)
                ?.map((v) => VehicleCount.fromJson(v))
                .toList() ??
            [],
        timestamp: json['timestamp'] != null
            ? DateTime.parse(json['timestamp'])
            : DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'hubId': hubId,
        'vehicleCounts': vehicleCounts.map((v) => v.toJson()).toList(),
        'timestamp': timestamp.toIso8601String(),
      };
}
