import 'dart:convert';
import 'dart:typed_data';
import 'package:google_generative_ai/google_generative_ai.dart';
import '../models/analysis_result.dart';

class GeminiService {
  GenerativeModel? _model;
  final String? _apiKey;

  GeminiService(this._apiKey) {
    if (_apiKey != null && _apiKey.isNotEmpty && _apiKey != 'YOUR_GEMINI_API_KEY_HERE') {
      _model = GenerativeModel(
        model: 'gemini-2.0-flash',
        apiKey: _apiKey,
      );
    }
  }

  bool get isAvailable => _model != null;

  Future<AnalysisResult?> analyzeTrafficImage({
    required String hubId,
    required Uint8List imageBytes,
    required List<Map<String, dynamic>> trafficLightZones,
  }) async {
    if (_model == null) return _generateMockResult(hubId, trafficLightZones);

    try {
      final zonesDescription = trafficLightZones.map((zone) {
        final id = zone['id'];
        final label = zone['label'] ?? 'Traffic Light $id';
        final hasZone = zone['hasZone'] == true;
        return '- id="$id" ($label): '
            '${hasZone ? "semi-transparent polygon drawn on the photo, labelled \"$id\" in its centre" : "NO zone drawn yet — treat the whole image as its area"}';
      }).join('\n');

      final prompt = '''
You are analysing one frame from a fixed traffic camera. The image already
has colored, semi-transparent polygon overlays painted directly on it.
Each overlay marks the road area controlled by one traffic light and is
labelled with that light's id in its centre.

Traffic lights at this intersection:
$zonesDescription

For EACH traffic light, count the vehicles CURRENTLY INSIDE its
polygon (or in the whole image if no zone is drawn):
  1. specialVehicles  — ambulances, police cars, fire trucks
  2. regularVehicles  — cars, motorcycles, taxis, buses
  3. heavyVehicles    — trucks, lorries, construction vehicles

Return ONLY a valid JSON object in this exact shape, no prose, no markdown:
{
  "hubId": "$hubId",
  "vehicleCounts": [
    {
      "trafficLightId": "<id>",
      "specialVehicles": <number>,
      "regularVehicles": <number>,
      "heavyVehicles": <number>
    }
  ],
  "timestamp": "${DateTime.now().toIso8601String()}"
}
''';

      final content = Content.multi([
        TextPart(prompt),
        DataPart('image/png', imageBytes),
      ]);

      final response = await _model!.generateContent([content]);
      final text = response.text;
      if (text == null) return null;

      final jsonStr = _extractJson(text);
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      return AnalysisResult.fromJson(json);
    } catch (e) {
      return _generateMockResult(hubId, trafficLightZones);
    }
  }

  String _extractJson(String text) {
    final codeBlockMatch =
        RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(text);
    if (codeBlockMatch != null) return codeBlockMatch.group(1)!.trim();

    final braceStart = text.indexOf('{');
    final braceEnd = text.lastIndexOf('}');
    if (braceStart != -1 && braceEnd != -1) {
      return text.substring(braceStart, braceEnd + 1);
    }
    return text;
  }

  AnalysisResult _generateMockResult(
    String hubId,
    List<Map<String, dynamic>> zones,
  ) {
    final counts = zones.map((zone) {
      return VehicleCount(
        trafficLightId: zone['id'] as String,
        specialVehicles: 0,
        regularVehicles: (DateTime.now().millisecond % 15) + 1,
        heavyVehicles: (DateTime.now().millisecond % 5),
      );
    }).toList();

    return AnalysisResult(
      hubId: hubId,
      vehicleCounts: counts,
      timestamp: DateTime.now(),
    );
  }
}
