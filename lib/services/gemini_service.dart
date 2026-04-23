import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import '../models/analysis_result.dart';

class GeminiService {
  GenerativeModel? _model;
  final String? _apiKey;
  final bool _testMode;

  GeminiService(this._apiKey, {bool testMode = false}) : _testMode = testMode {
    if (_apiKey != null && _apiKey.isNotEmpty && _apiKey != 'YOUR_GEMINI_API_KEY_HERE') {
      _model = GenerativeModel(
        model: 'gemini-2.5-flash',
        apiKey: _apiKey,
      );
    }
  }

  bool get isAvailable => _model != null;
  bool get isTestMode => _testMode;

  Future<AnalysisResult?> analyzeTrafficImage({
    required String hubId,
    required Uint8List imageBytes,
    required List<Map<String, dynamic>> trafficLightZones,
    List<Map<String, dynamic>> outboundLinks = const [],
  }) async {
    final sw = Stopwatch()..start();
    debugPrint(
      '[Gemini] request hub=$hubId bytes=${imageBytes.lengthInBytes} '
      'zones=${trafficLightZones.length} links=${outboundLinks.length} testMode=$_testMode',
    );
    if (_testMode) {
      final test = _generateTestResult(hubId, trafficLightZones);
      sw.stop();
      debugPrint(
        '[Gemini] test-mode hub=$hubId latency=${sw.elapsedMilliseconds}ms '
        'vehicleCounts=${test.vehicleCounts.length}',
      );
      _logVehicleBreakdown(hubId, test);
      return test;
    }
    if (_model == null) {
      final mock = _generateMockResult(hubId, trafficLightZones);
      sw.stop();
      debugPrint(
        '[Gemini] unavailable hub=$hubId using-mock '
        'latency=${sw.elapsedMilliseconds}ms',
      );
      _logVehicleBreakdown(hubId, mock);
      return mock;
    }

    try {
      final zonesDescription = trafficLightZones.map((zone) {
        final id = zone['id'];
        final label = zone['label'] ?? 'Traffic Light $id';
        final hasZone = zone['hasZone'] == true;
        return '- id="$id" ($label): '
            '${hasZone ? "semi-transparent polygon drawn on the photo, labelled \"$id\" in its centre" : "NO zone drawn yet — treat the whole image as its area"}';
      }).join('\n');
      final linksDescription = outboundLinks.isEmpty
          ? 'No downstream links configured for this hub.'
          : outboundLinks
              .map((link) =>
                  '- ${link['fromTrafficLightId']} -> ${link['toHubId']}:${link['toTrafficLightId']}')
              .join('\n');

      final prompt = '''
You are analysing one frame from a fixed traffic camera. The image already
has colored, semi-transparent polygon overlays painted directly on it.
Each overlay marks the road area controlled by one traffic light and is
labelled with that light's id in its centre.

Traffic lights at this intersection:
$zonesDescription

Directed downstream links from this hub (traffic flow):
$linksDescription

When selecting priorities, avoid overloading linked downstream lights:
if flow from light A is linked to B and B is already crowded, be conservative
about giving long green to A.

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
      if (text == null) {
        final fallback = _generateMockResult(hubId, trafficLightZones);
        sw.stop();
        debugPrint(
          '[Gemini] fallback hub=$hubId reason="empty-response" source=mock '
          'latency=${sw.elapsedMilliseconds}ms',
        );
        return fallback;
      }

      final jsonStr = _extractJson(text);
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      final parsed = AnalysisResult.fromJson(json);
      sw.stop();
      debugPrint(
        '[Gemini] success hub=$hubId latency=${sw.elapsedMilliseconds}ms '
        'vehicleCounts=${parsed.vehicleCounts.length}',
      );
      _logVehicleBreakdown(hubId, parsed);
      return parsed;
    } catch (e) {
      final mock = _generateMockResult(hubId, trafficLightZones);
      sw.stop();
      debugPrint(
        '[Gemini] error hub=$hubId reason="$e" fallback=mock '
        'latency=${sw.elapsedMilliseconds}ms',
      );
      _logVehicleBreakdown(hubId, mock);
      return mock;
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

  AnalysisResult _generateTestResult(
    String hubId,
    List<Map<String, dynamic>> zones,
  ) {
    final payload = <String, dynamic>{
      'hubId': hubId,
      'vehicleCounts': [
        for (final entry in zones.asMap().entries)
          {
            'trafficLightId': entry.value['id'] as String,
            'specialVehicles': entry.key == 0 ? 1 : 0,
            'regularVehicles': 4 + (entry.key % 4),
            'heavyVehicles': (entry.key + 1) % 3,
          },
      ],
      'timestamp': DateTime.now().toIso8601String(),
    };
    return AnalysisResult.fromJson(payload);
  }

  void _logVehicleBreakdown(String hubId, AnalysisResult result) {
    for (final c in result.vehicleCounts) {
      debugPrint(
        '[Gemini] hub=$hubId zone=${c.trafficLightId} '
        'special=${c.specialVehicles} regular=${c.regularVehicles} heavy=${c.heavyVehicles}',
      );
    }
  }
}
