import 'analysis_result.dart';
import 'traffic_light.dart';

class TrafficLightSnapshot {
  final String trafficLightId;
  final TrafficLightState state;
  final int remainingSeconds;

  const TrafficLightSnapshot({
    required this.trafficLightId,
    required this.state,
    required this.remainingSeconds,
  });

  Map<String, dynamic> toJson() => {
        'trafficLightId': trafficLightId,
        'state': state.name,
        'remainingSeconds': remainingSeconds,
      };

  factory TrafficLightSnapshot.fromJson(Map<String, dynamic> json) =>
      TrafficLightSnapshot(
        trafficLightId: json['trafficLightId'],
        state: TrafficLightState.values.byName(json['state']),
        remainingSeconds: json['remainingSeconds'] ?? 0,
      );
}

class HubStateRecord {
  final String hubId;
  final DateTime timestamp;
  final AnalysisResult? analysis;
  final List<TrafficLightSnapshot> trafficLightStates;

  const HubStateRecord({
    required this.hubId,
    required this.timestamp,
    this.analysis,
    this.trafficLightStates = const [],
  });

  Map<String, dynamic> toJson() => {
        'hubId': hubId,
        'timestamp': timestamp.toIso8601String(),
        'analysis': analysis?.toJson(),
        'trafficLightStates':
            trafficLightStates.map((s) => s.toJson()).toList(),
      };

  factory HubStateRecord.fromJson(Map<String, dynamic> json) =>
      HubStateRecord(
        hubId: json['hubId'],
        timestamp: DateTime.parse(json['timestamp']),
        analysis: json['analysis'] != null
            ? AnalysisResult.fromJson(json['analysis'])
            : null,
        trafficLightStates: (json['trafficLightStates'] as List?)
                ?.map((s) => TrafficLightSnapshot.fromJson(s))
                .toList() ??
            [],
      );
}
