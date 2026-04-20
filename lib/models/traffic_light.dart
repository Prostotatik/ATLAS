import 'dart:ui';

enum TrafficLightState { red, yellow, green }

class TrafficLight {
  final String id;
  String label;
  Color color;
  TrafficLightState currentState;
  int greenDuration;
  int yellowDuration;
  int redDuration;
  List<Offset> overlayPoints;

  TrafficLight({
    required this.id,
    String? label,
    required this.color,
    this.currentState = TrafficLightState.red,
    this.greenDuration = 30,
    this.yellowDuration = 5,
    this.redDuration = 30,
    this.overlayPoints = const [],
  }) : label = label ?? 'Traffic Light $id';

  int get totalCycleDuration => greenDuration + yellowDuration + redDuration;

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'color': color.toARGB32(),
        'currentState': currentState.name,
        'greenDuration': greenDuration,
        'yellowDuration': yellowDuration,
        'redDuration': redDuration,
        'overlayPoints':
            overlayPoints.map((p) => {'dx': p.dx, 'dy': p.dy}).toList(),
      };

  factory TrafficLight.fromJson(Map<String, dynamic> json) => TrafficLight(
        id: json['id'],
        label: json['label'],
        color: Color(json['color']),
        currentState: TrafficLightState.values.byName(json['currentState']),
        greenDuration: json['greenDuration'] ?? 30,
        yellowDuration: json['yellowDuration'] ?? 5,
        redDuration: json['redDuration'] ?? 30,
        overlayPoints: (json['overlayPoints'] as List?)
                ?.map((p) => Offset(
                    (p['dx'] as num).toDouble(), (p['dy'] as num).toDouble()))
                .toList() ??
            [],
      );
}
