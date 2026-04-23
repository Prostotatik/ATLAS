/// Traffic light simulation driver for ATLAS.
///
/// Simulates physical hub boards (board + camera) that aren't available to
/// deploy for real yet. The *placement* of each hub (location, name,
/// traffic lights, overlay zones, update interval) is configured by the
/// user in the ATLAS panel — this driver only impersonates the hardware
/// that pushes photos.
///
/// How the pairing works:
///   1. Each simulated board has a fixed MAC in `simulation/hubs.json`
///      (e.g. `SIM:HUB_1`).
///   2. The user creates a hub in the ATLAS panel and sets its MAC to
///      that value to "plug it in".
///   3. Every second the driver scans its specs. For each paired board it
///      pushes the next preloaded photo once the panel hub's
///      `updateIntervalSeconds` has elapsed since the last push.
///
/// Photos: `simulation/<slug>/images/image_{n}.png`
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/hub.dart';
import '../providers/app_state.dart';

const String _configAsset = 'simulation/hubs.json';

String _imageAsset(String slug, int n) =>
    'simulation/$slug/images/image_$n.png';

class SimulationService {
  static const _healthInterval = Duration(seconds: 5);
  final AppState appState;

  SimulationService(this.appState);

  int maxImagesPerHub = 10;
  List<SimHubSpec> _specs = [];

  Timer? _timer;

  /// Preloaded image bytes keyed by simulated MAC address.
  final Map<String, List<Uint8List>> _imagesByMac = {};

  /// Per-MAC frame counter — advances each push so we cycle through images.
  final Map<String, int> _frameByMac = {};

  /// Per-MAC "next push due" timestamp (absolute).
  final Map<String, DateTime> _nextFeedDueByMac = {};
  final Map<String, DateTime> _nextAiDueByMac = {};

  bool get isRunning => _timer != null;

  /// Total number of simulated boards defined in `hubs.json`.
  int get hubCount => _specs.length;

  /// Specs available. Useful for the UI to display MAC hints.
  List<SimHubSpec> get specs => List.unmodifiable(_specs);

  /// How many simulated boards are currently paired with an ATLAS hub
  /// (i.e. a hub in the panel has a matching MAC address).
  int get connectedCount => _specs
      .where((s) => appState.hubs.any((h) => h.macAddress == s.macAddress))
      .length;

  Future<void> start() async {
    if (isRunning) return;
    if (_specs.isEmpty) await _loadConfig();
    await _preloadImages();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _nextFeedDueByMac.clear();
    _nextAiDueByMac.clear();
  }

  Future<void> _loadConfig() async {
    try {
      final raw = await rootBundle.loadString(_configAsset);
      final map = jsonDecode(raw) as Map<String, dynamic>;
      maxImagesPerHub = (map['maxImagesPerHub'] as num?)?.toInt() ?? 10;
      _specs = (map['hubs'] as List)
          .map((h) => SimHubSpec.fromJson(h as Map<String, dynamic>))
          .toList();
    } catch (_) {
      _specs = [];
    }
  }

  Future<void> _preloadImages() async {
    _imagesByMac.clear();

    // Ask Flutter for the list of bundled assets so we only try to fetch
    // files that actually exist — otherwise Flutter Web prints a noisy
    // `HTTP 404` line per missing `image_N.png` and adds round-trip
    // latency to startup.
    AssetManifest? manifest;
    try {
      manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    } catch (_) {
      manifest = null;
    }

    await Future.wait(_specs.map((spec) async {
      final existing = <int>[];
      for (int j = 1; j <= maxImagesPerHub; j++) {
        final path = _imageAsset(spec.slug, j);
        if (manifest != null) {
          if (manifest.listAssets().contains(path)) existing.add(j);
        } else {
          // Fallback: probe sequentially and stop on first miss.
          try {
            await rootBundle.load(path);
            existing.add(j);
          } catch (_) {
            break;
          }
        }
      }

      final bytes = await Future.wait(existing.map((j) async {
        final data = await rootBundle.load(_imageAsset(spec.slug, j));
        return data.buffer.asUint8List();
      }));
      _imagesByMac[spec.macAddress] = bytes;
    }));
  }

  Future<void> _tick() async {
    if (!isRunning) return;
    final now = DateTime.now();

    for (final spec in _specs) {
      final matches =
          appState.hubs.where((h) => h.macAddress == spec.macAddress);
      if (matches.isEmpty) {
        // Unpaired — forget its schedule.
        _nextFeedDueByMac.remove(spec.macAddress);
        _nextAiDueByMac.remove(spec.macAddress);
        continue;
      }
      final hub = matches.first;
      final intervalSec = hub.updateIntervalSeconds.clamp(1, 86400);
      final aiInterval = Duration(seconds: intervalSec);

      var feedDue = _nextFeedDueByMac[spec.macAddress];
      feedDue ??= now.add(_healthInterval);
      _nextFeedDueByMac[spec.macAddress] = feedDue;
      final shouldSendFeed = !now.isBefore(feedDue);

      var aiDue = _nextAiDueByMac[spec.macAddress];
      aiDue ??= now.add(aiInterval);
      _nextAiDueByMac[spec.macAddress] = aiDue;
      final shouldRunAi = !now.isBefore(aiDue);

      if (!shouldSendFeed && !shouldRunAi) continue;

      final imgs = _imagesByMac[spec.macAddress];
      Uint8List? bytes;
      if (imgs != null && imgs.isNotEmpty) {
        final frame = _frameByMac[spec.macAddress] ?? 0;
        bytes = imgs[frame % imgs.length];
        _frameByMac[spec.macAddress] = frame + 1;
      }

      if (shouldSendFeed) {
        _nextFeedDueByMac[spec.macAddress] = now.add(_healthInterval);
        await appState.submitHubPhoto(
          hub,
          bytes,
          runAi: shouldRunAi && hub.controlMode == HubControlMode.ai,
        );
      } else if (shouldRunAi && hub.controlMode == HubControlMode.ai) {
        await appState.runAiForHub(hub);
      }

      if (shouldRunAi) {
        _nextAiDueByMac[spec.macAddress] = now.add(aiInterval);
      }
    }
  }
}

/// Declarative spec for one simulated hub board.
class SimHubSpec {
  final String slug;
  final String macAddress;

  SimHubSpec({required this.slug, required this.macAddress});

  factory SimHubSpec.fromJson(Map<String, dynamic> json) => SimHubSpec(
        slug: json['slug'] as String,
        macAddress: json['macAddress'] as String,
      );
}
