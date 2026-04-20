import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/hub.dart';
import '../models/traffic_light.dart';
import '../models/hub_state_record.dart';
import '../models/notification_item.dart';
import '../services/gemini_service.dart';
import '../services/overlay_compositor.dart';
import '../services/simulation_service.dart';
import '../services/storage_service.dart';
import '../services/traffic_calculator.dart';
import '../utils/constants.dart';

class AppState extends ChangeNotifier {
  final StorageService _storage;
  final GeminiService _gemini;
  final _uuid = const Uuid();

  List<Hub> _hubs = [];
  List<HubStateRecord> _stateRecords = [];
  List<NotificationItem> _notifications = [];
  Hub? _selectedHub;
  bool _isLoading = false;

  double cursorLat = AppDefaults.defaultLat;
  double cursorLng = AppDefaults.defaultLng;
  double cursorAlt = 0.0;
  double cursorHdg = 0.0;

  SimulationService? _simulation;
  StreamSubscription<List<Hub>>? _hubsSub;

  AppState({
    required StorageService storage,
    required GeminiService gemini,
  })  : _storage = storage,
        _gemini = gemini;

  @override
  void dispose() {
    _hubsSub?.cancel();
    super.dispose();
  }

  List<Hub> get hubs => List.unmodifiable(_hubs);
  List<HubStateRecord> get stateRecords => List.unmodifiable(_stateRecords);
  List<NotificationItem> get notifications => List.unmodifiable(_notifications);
  Hub? get selectedHub => _selectedHub;
  bool get isLoading => _isLoading;

  int get totalHubs => _hubs.length;
  int get totalCameras => _hubs.fold(0, (sum, h) => sum + h.cameraCount);
  int get totalTrafficLights =>
      _hubs.fold(0, (sum, h) => sum + h.trafficLightCount);

  bool get isSimulationRunning => _simulation?.isRunning ?? false;
  int get simulationHubCount => _simulation?.hubCount ?? 0;
  int get simulationConnectedCount => _simulation?.connectedCount ?? 0;

  /// MAC addresses of simulated hub boards (e.g. `SIM:HUB_1`). The user
  /// types one of these into a hub's MAC field in the panel to pair it
  /// with the simulation.
  List<String> get simulationMacs =>
      _simulation?.specs.map((s) => s.macAddress).toList() ?? const [];

  void attachSimulation(SimulationService sim) {
    _simulation = sim;
  }

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    // Surface Firestore errors as visible notifications instead of
    // silently debugPrint-ing them to the browser console.
    String? lastStorageErrorKey;
    _storage.onError = (op, error) {
      final errStr = error.toString();
      final isPermission = errStr.contains('permission-denied') ||
          errStr.contains('PERMISSION_DENIED');
      final msg = isPermission
          ? '$op denied by Firestore rules. Deploy `firestore.rules` '
              '(`firebase deploy --only firestore:rules`) or paste '
              '`allow read, write: if true` in the Rules tab.'
          : '$op → $errStr';
      // Dedupe — a repeated identical failure shouldn't spam the panel.
      final key = '$op|${errStr.hashCode}';
      if (key == lastStorageErrorKey) return;
      lastStorageErrorKey = key;
      _addNotification('Storage Error', msg, NotificationSeverity.critical);
      notifyListeners();
    };

    // Parallelize initial Firestore reads so the map appears sooner.
    final initial = await Future.wait([
      _storage.loadHubs(),
      _storage.loadStateRecords(),
    ]);
    _hubs = initial[0] as List<Hub>;
    _stateRecords = initial[1] as List<HubStateRecord>;

    _addNotification(
      'System Online',
      _storage.isReady
          ? 'ATLAS synced with Firestore · ${_hubs.length} hubs'
          : 'ATLAS running without Firestore (check .env) · state will not persist',
      _storage.isReady
          ? NotificationSeverity.info
          : NotificationSeverity.warning,
    );

    // Live-sync hub docs from Firestore. When another client (or browser
    // tab) changes something, we pick it up immediately. Local photo
    // bytes are never synced, so preserve them across merges.
    _hubsSub = _storage.watchHubs().listen(_onRemoteHubs);

    _isLoading = false;
    notifyListeners();

    // Kick off the physical-hub simulator in the background so the map
    // appears immediately. Preloading camera images can take a moment,
    // and we don't want the user staring at a white screen for it.
    unawaited(_bootSimulator());
  }

  Future<void> _bootSimulator() async {
    final sim = _simulation;
    if (sim == null || sim.isRunning) return;
    await sim.start();
    _addNotification(
      'Simulation Online',
      '${sim.hubCount} simulated boards active · '
          '${sim.connectedCount} paired',
      NotificationSeverity.info,
    );
    notifyListeners();
  }

  void _onRemoteHubs(List<Hub> remote) {
    // Preserve locally-held photo blobs (we intentionally don't sync them
    // to Firestore — see StorageService._hubToFirestore).
    final photoByHub = <String, (String?, String?)>{
      for (final h in _hubs) h.id: (h.lastPhotoBase64, h.overlayPhotoBase64),
    };
    for (final h in remote) {
      final photos = photoByHub[h.id];
      if (photos != null) {
        h.lastPhotoBase64 = photos.$1;
        h.overlayPhotoBase64 = photos.$2;
      }
    }

    final prev = _selectedHub;
    _hubs = remote;
    if (prev != null) {
      _selectedHub = _hubs.where((h) => h.id == prev.id).firstOrNull;
    }
    notifyListeners();
  }

  Hub addHub() {
    final id = (_hubs.length + 1).toString();
    final hub = Hub(
      id: _uuid.v4().substring(0, 8),
      name: 'Hub $id',
      latitude: AppDefaults.defaultLat + (_hubs.length * 0.002),
      longitude: AppDefaults.defaultLng + (_hubs.length * 0.002),
    );
    _hubs.add(hub);
    _storage.saveHubs(_hubs);
    _addNotification(
      'Hub Added',
      '${hub.name} has been registered',
      NotificationSeverity.info,
    );
    notifyListeners();
    return hub;
  }

  void selectHub(Hub? hub) {
    _selectedHub = hub;
    notifyListeners();
  }

  void updateHub(Hub hub) {
    final idx = _hubs.indexWhere((h) => h.id == hub.id);
    if (idx != -1) {
      _hubs[idx] = hub;
      _storage.saveHubs(_hubs);
      notifyListeners();
    }
  }

  void removeHub(String hubId) {
    _hubs.removeWhere((h) => h.id == hubId);
    if (_selectedHub?.id == hubId) _selectedHub = null;
    _storage.saveHubs(_hubs);
    notifyListeners();
  }

  TrafficLight addTrafficLight(String hubId) {
    final hub = _hubs.firstWhere((h) => h.id == hubId);
    final nextIndex = hub.trafficLights.length;
    final tl = TrafficLight(
      id: (nextIndex + 1).toString(),
      color: TrafficLightColors.getColor(nextIndex),
    );
    hub.trafficLights = [...hub.trafficLights, tl];
    _storage.saveHubs(_hubs);
    notifyListeners();
    return tl;
  }

  void updateTrafficLight(String hubId, TrafficLight tl) {
    final hub = _hubs.firstWhere((h) => h.id == hubId);
    final idx = hub.trafficLights.indexWhere((t) => t.id == tl.id);
    if (idx != -1) {
      hub.trafficLights[idx] = tl;
      _storage.saveHubs(_hubs);
      notifyListeners();
    }
  }

  void removeTrafficLight(String hubId, String tlId) {
    final hub = _hubs.firstWhere((h) => h.id == hubId);
    hub.trafficLights = hub.trafficLights.where((t) => t.id != tlId).toList();
    _storage.saveHubs(_hubs);
    notifyListeners();
  }

  void saveOverlayForHub(String hubId, String overlayBase64) {
    final hub = _hubs.firstWhere((h) => h.id == hubId);
    hub.overlayPhotoBase64 = overlayBase64;
    _storage.saveHubs(_hubs);
    notifyListeners();
  }

  void updateCursorPosition(double lat, double lng,
      {double? alt, double? hdg}) {
    cursorLat = lat;
    cursorLng = lng;
    if (alt != null) cursorAlt = alt;
    if (hdg != null) cursorHdg = hdg;
    notifyListeners();
  }

  /// A hub board (real or simulated) pushes a fresh photo to ATLAS.
  /// ATLAS runs AI analysis + calculator and returns updated traffic light
  /// states (green/red) for that hub.
  Future<void> submitHubPhoto(Hub hub, Uint8List? imageBytes) async {
    if (imageBytes != null && imageBytes.isNotEmpty) {
      hub.lastPhotoBase64 = base64Encode(imageBytes);
    }
    hub.isOnline = true;
    await _analyze(hub, imageBytes);
  }

  Future<void> _analyze(Hub hub, Uint8List? providedBytes) async {
    if (hub.trafficLights.isEmpty) {
      hub.lastUpdated = DateTime.now();
      _storage.saveHubs(_hubs);
      notifyListeners();
      return;
    }

    final zones = hub.trafficLights.map((tl) => {
          'id': tl.id,
          'label': tl.label,
          'color': tl.color.toARGB32().toRadixString(16),
          // Normalized [0..1] polygon — AI doesn't need raw coords since
          // the same polygon is rendered directly onto the photo below.
          'hasZone': tl.overlayPoints.length >= 3,
        }).toList();

    Uint8List rawBytes;
    if (providedBytes != null && providedBytes.isNotEmpty) {
      rawBytes = providedBytes;
    } else if (hub.lastPhotoBase64 != null &&
        hub.lastPhotoBase64!.isNotEmpty) {
      try {
        rawBytes = base64Decode(hub.lastPhotoBase64!);
      } catch (_) {
        rawBytes = Uint8List(0);
      }
    } else {
      rawBytes = Uint8List(0);
    }

    // Per plan: composite colored zone overlays onto the photo before
    // sending to the AI, so Gemini visually sees which road area belongs
    // to which traffic light. This uses the zones drawn once by the user
    // in the Overlay Editor, applied automatically on every push.
    Uint8List bytes = rawBytes;
    if (rawBytes.isNotEmpty) {
      final composed = await OverlayCompositor.draw(
        photoBytes: rawBytes,
        trafficLights: hub.trafficLights,
      );
      if (composed != null) bytes = composed;
    }

    final result = await _gemini.analyzeTrafficImage(
      hubId: hub.id,
      imageBytes: bytes,
      trafficLightZones: zones,
    );

    if (result != null) {
      final decisions = TrafficCalculator.calculate(result);
      for (final decision in decisions) {
        final tl = hub.trafficLights
            .where((t) => t.id == decision.trafficLightId)
            .firstOrNull;
        if (tl != null) {
          // Plan: only green/red (yellow is a transition, not persistent).
          tl.currentState = decision.newState == TrafficLightState.green
              ? TrafficLightState.green
              : TrafficLightState.red;
          tl.greenDuration = decision.suggestedGreenDuration;
        }
      }

      final record = HubStateRecord(
        hubId: hub.id,
        timestamp: DateTime.now(),
        analysis: result,
        trafficLightStates: hub.trafficLights
            .map((tl) => TrafficLightSnapshot(
                  trafficLightId: tl.id,
                  state: tl.currentState,
                  remainingSeconds: tl.greenDuration,
                ))
            .toList(),
      );

      _stateRecords.add(record);
      await _storage.saveStateRecord(record);

      hub.lastUpdated = DateTime.now();
      _storage.saveHubs(_hubs);
      notifyListeners();
    }
  }


  void _addNotification(
    String title,
    String message,
    NotificationSeverity severity,
  ) {
    _notifications.insert(
      0,
      NotificationItem(
        id: _uuid.v4(),
        title: title,
        message: message,
        timestamp: DateTime.now(),
        severity: severity,
      ),
    );
    if (_notifications.length > 50) {
      _notifications = _notifications.sublist(0, 50);
    }
  }
}
