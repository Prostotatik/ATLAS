import '../models/analysis_result.dart';
import '../models/traffic_light.dart';

class TrafficDecision {
  final String trafficLightId;
  final TrafficLightState newState;
  final int suggestedGreenDuration;

  const TrafficDecision({
    required this.trafficLightId,
    required this.newState,
    required this.suggestedGreenDuration,
  });
}

class TrafficCalculator {
  static const int _minGreenDuration = 10;
  static const int _maxGreenDuration = 90;
  static const int _defaultCycleDuration = 120;
  static const double _specialVehicleWeight = 10.0;
  static const double _regularVehicleWeight = 1.0;
  static const double _heavyVehicleWeight = 2.0;

  static List<TrafficDecision> calculate(AnalysisResult analysis) {
    if (analysis.vehicleCounts.isEmpty) return [];

    final hasEmergency = analysis.vehicleCounts
        .any((vc) => vc.specialVehicles > 0);

    if (hasEmergency) {
      return _handleEmergency(analysis);
    }

    return _handleNormalTraffic(analysis);
  }

  static List<TrafficDecision> _handleEmergency(AnalysisResult analysis) {
    final decisions = <TrafficDecision>[];

    final emergencyLanes = analysis.vehicleCounts
        .where((vc) => vc.specialVehicles > 0)
        .toList();
    final nonEmergencyLanes = analysis.vehicleCounts
        .where((vc) => vc.specialVehicles == 0)
        .toList();

    for (final lane in emergencyLanes) {
      decisions.add(TrafficDecision(
        trafficLightId: lane.trafficLightId,
        newState: TrafficLightState.green,
        suggestedGreenDuration: _maxGreenDuration,
      ));
    }

    for (final lane in nonEmergencyLanes) {
      decisions.add(TrafficDecision(
        trafficLightId: lane.trafficLightId,
        newState: TrafficLightState.red,
        suggestedGreenDuration: _minGreenDuration,
      ));
    }

    return decisions;
  }

  static List<TrafficDecision> _handleNormalTraffic(AnalysisResult analysis) {
    final decisions = <TrafficDecision>[];

    double totalWeight = 0;
    final weights = <String, double>{};

    for (final vc in analysis.vehicleCounts) {
      final w = vc.specialVehicles * _specialVehicleWeight +
          vc.regularVehicles * _regularVehicleWeight +
          vc.heavyVehicles * _heavyVehicleWeight;
      weights[vc.trafficLightId] = w;
      totalWeight += w;
    }

    if (totalWeight == 0) {
      for (final vc in analysis.vehicleCounts) {
        decisions.add(TrafficDecision(
          trafficLightId: vc.trafficLightId,
          newState: TrafficLightState.green,
          suggestedGreenDuration:
              _defaultCycleDuration ~/ analysis.vehicleCounts.length,
        ));
      }
      return decisions;
    }

    String? highestId;
    double highestWeight = -1;

    for (final entry in weights.entries) {
      final proportion = entry.value / totalWeight;
      final greenTime =
          (proportion * _defaultCycleDuration).round().clamp(
              _minGreenDuration, _maxGreenDuration);

      if (entry.value > highestWeight) {
        highestWeight = entry.value;
        highestId = entry.key;
      }

      decisions.add(TrafficDecision(
        trafficLightId: entry.key,
        newState: TrafficLightState.red,
        suggestedGreenDuration: greenTime,
      ));
    }

    final idx = decisions.indexWhere((d) => d.trafficLightId == highestId);
    if (idx != -1) {
      decisions[idx] = TrafficDecision(
        trafficLightId: highestId!,
        newState: TrafficLightState.green,
        suggestedGreenDuration: decisions[idx].suggestedGreenDuration,
      );
    }

    return decisions;
  }
}
