import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/hub.dart';
import '../models/traffic_light.dart';
import '../models/traffic_link.dart';
import '../models/hub_state_record.dart';
import '../models/notification_item.dart';
import '../services/gemini_service.dart';
import '../services/overlay_compositor.dart';
import '../services/simulation_service.dart';
import '../services/storage_service.dart';
import '../services/traffic_calculator.dart';
import '../utils/constants.dart';

class AppState extends ChangeNotifier {
  static const _aiNoDataTimeout = Duration(seconds: 120);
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
  StreamSubscription<List<TrafficLink>>? _linksSub;
  Timer? _statusTicker;
  final Map<String, int> _autoActiveIndexByHub = {};
  final Map<String, DateTime> _autoNextSwitchAtByHub = {};
  final Set<String> _aiNoZonesNotifiedHubIds = {};
  final Map<String, Map<String, int>> _nonGreenStreakByHub = {};
  bool _isLinkMode = false;
  LinkEndpoint? _pendingLinkSource;

  AppState({
    required StorageService storage,
    required GeminiService gemini,
  })  : _storage = storage,
        _gemini = gemini;

  @override
  void dispose() {
    _hubsSub?.cancel();
    _linksSub?.cancel();
    _statusTicker?.cancel();
    super.dispose();
  }

  List<Hub> get hubs => List.unmodifiable(_hubs);
  List<HubStateRecord> get stateRecords => List.unmodifiable(_stateRecords);
  List<NotificationItem> get notifications => List.unmodifiable(_notifications);
  Hub? get selectedHub => _selectedHub;
  bool get isLoading => _isLoading;
  bool get isLinkMode => _isLinkMode;
  LinkEndpoint? get pendingLinkSource => _pendingLinkSource;
  final Map<String, TrafficLink> _linksById = {};
  final Map<String, TrafficLink> _pendingLinkUpserts = {};
  final Set<String> _pendingLinkDeletes = {};
  List<TrafficLink> get trafficLinks =>
      _linksById.values.toList(growable: false);
  List<TrafficLink> linksForHub(String hubId) => _outgoingLinksForHub(hubId);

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
      _storage.loadLinks(),
    ]);
    _hubs = initial[0] as List<Hub>;
    _stateRecords = initial[1] as List<HubStateRecord>;
    final loadedLinks = initial[2] as List<TrafficLink>;
    if (loadedLinks.isNotEmpty) {
      _setLinks(loadedLinks);
    } else {
      // Migration fallback for legacy embedded links on hub docs.
      final legacy = _hubs.expand((h) => h.outgoingLinks).toList(growable: false);
      _setLinks(legacy);
      unawaited(_migrateLegacyLinksToCollection());
    }
    _applyLinksProjectionToHubs();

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
    _linksSub = _storage.watchLinks().listen(_onRemoteLinks);

    _isLoading = false;
    notifyListeners();

    // Kick off the physical-hub simulator in the background so the map
    // appears immediately. Preloading camera images can take a moment,
    // and we don't want the user staring at a white screen for it.
    unawaited(_bootSimulator());

    // Keep derived status colors (AI timeout) and Auto cycle states fresh.
    _statusTicker?.cancel();
    _statusTicker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _onStatusTick(),
    );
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
    _applyLinksProjectionToHubs();
    final totalLinks = _hubs.fold<int>(0, (sum, h) => sum + h.outgoingLinks.length);
    debugPrint('[Link] loaded hubs=${_hubs.length} links=$totalLinks');
    _syncSafetyStreakState();
    _clearInvalidLinkSelection();
    if (prev != null) {
      _selectedHub = _hubs.where((h) => h.id == prev.id).firstOrNull;
    }
    notifyListeners();
  }

  void _onRemoteLinks(List<TrafficLink> remoteLinks) {
    _setLinks(remoteLinks);
    // Keep optimistic local mutations visible until write completes.
    for (final entry in _pendingLinkUpserts.entries) {
      _linksById[entry.key] = entry.value;
    }
    for (final linkId in _pendingLinkDeletes) {
      _linksById.remove(linkId);
    }
    _applyLinksProjectionToHubs();
    final totalLinks = _linksById.length;
    debugPrint('[Link] loaded-links count=$totalLinks');
    _clearInvalidLinkSelection();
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
      final prevMode = _hubs[idx].controlMode;
      _hubs[idx] = hub;
      if (prevMode != hub.controlMode) {
        if (prevMode == HubControlMode.ai &&
            hub.controlMode == HubControlMode.auto) {
          _resetHubRuntimeState(
            hub,
            clearAiNoDataMarker: true,
            clearAutoCycleState: true,
          );
          _runAutoCycle(hub, now: DateTime.now(), forceInit: true);
        } else if (prevMode == HubControlMode.auto &&
            hub.controlMode == HubControlMode.ai) {
          _resetHubRuntimeState(
            hub,
            restartAiNoDataWindow: true,
            clearAutoCycleState: true,
          );
        }
      }
      _storage.saveHubs(_hubs);
      notifyListeners();
    }
  }

  Future<void> removeHub(String hubId) async {
    final hub = _hubs.where((h) => h.id == hubId).firstOrNull;
    if (hub != null) {
      _resetHubRuntimeState(hub, clearAiNoDataMarker: true);
    }
    _aiNoZonesNotifiedHubIds.remove(hubId);
    _nonGreenStreakByHub.remove(hubId);
    _hubs.removeWhere((h) => h.id == hubId);
    final touchedHubIds = _removeLinksForHubLocal(hubId);
    await _storage.deleteLinksForHub(hubId);
    await _persistLegacyLinksForHubIds(
      touchedHubIds.where((id) => id != hubId).toSet(),
      reason: 'cascade-remove-hub',
    );
    _clearInvalidLinkSelection();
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

  Future<void> removeTrafficLight(String hubId, String tlId) async {
    final hub = _hubs.firstWhere((h) => h.id == hubId);
    hub.trafficLights = hub.trafficLights.where((t) => t.id != tlId).toList();
    final touchedHubIds = _removeLinksForTrafficLightLocal(hubId, tlId);
    await _storage.deleteLinksForTrafficLight(hubId, tlId);
    await _persistLegacyLinksForHubIds(
      touchedHubIds,
      reason: 'cascade-remove-traffic-light',
    );
    _nonGreenStreakByHub[hubId]?.remove(tlId);
    _clearInvalidLinkSelection();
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
  Future<void> submitHubPhoto(
    Hub hub,
    Uint8List? imageBytes, {
    bool runAi = true,
  }) async {
    final now = DateTime.now();
    if (imageBytes != null && imageBytes.isNotEmpty) {
      hub.lastPhotoBase64 = base64Encode(imageBytes);
    }
    hub.lastPhotoAt = now;
    hub.isOnline = true;
    debugPrint(
      '[Feed] received hub=${hub.id} mac=${hub.macAddress} '
      'bytes=${imageBytes?.length ?? 0}',
    );
    if (hub.controlMode == HubControlMode.auto) {
      _resetHubRuntimeState(hub, clearAutoCycleState: true);
      _runAutoCycle(hub, now: now, forceInit: true);
      hub.lastUpdated = now;
      _storage.saveHubs(_hubs);
      notifyListeners();
      return;
    }
    if (runAi) {
      await runAiForHub(hub, imageBytes: imageBytes);
      return;
    }
    hub.lastUpdated = now;
    _storage.saveHubs(_hubs);
    notifyListeners();
  }

  Future<void> runAiForHub(Hub hub, {Uint8List? imageBytes}) async {
    if (!_canRunAiForHub(hub)) {
      if (_aiNoZonesNotifiedHubIds.add(hub.id)) {
        _addNotification(
          'AI Skipped',
          '${hub.name}: setup at least one zone before AI analysis',
          NotificationSeverity.warning,
        );
      }
      debugPrint(
        '[AI] skipped hub=${hub.id} reason=no-zones lights=${hub.trafficLights.length}',
      );
      notifyListeners();
      return;
    }
    _aiNoZonesNotifiedHubIds.remove(hub.id);
    debugPrint(
      '[AI] sent hub=${hub.id} mode=${hub.controlMode.name} '
      'outLinks=${_outgoingLinksForHub(hub.id).length}',
    );
    await _analyze(hub, imageBytes);
  }

  bool _canRunAiForHub(Hub hub) {
    if (hub.trafficLights.isEmpty) return false;
    return hub.trafficLights.any((tl) => tl.overlayPoints.length >= 3);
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
    final linksPayload = _outgoingLinksForHub(hub.id).map((l) {
      return {
        'fromHubId': l.fromHubId,
        'fromTrafficLightId': l.fromTrafficLightId,
        'toHubId': l.toHubId,
        'toTrafficLightId': l.toTrafficLightId,
      };
    }).toList(growable: false);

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
      outboundLinks: linksPayload,
    );

    if (result != null) {
        debugPrint(
          '[AI] result hub=${hub.id} '
          'vehicleCounts=${result.vehicleCounts.length}',
        );
      final decisions =
          _applySafetyOverride(hub, TrafficCalculator.calculate(result));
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

  HubVisualStatus visualStatusForHub(Hub hub, {DateTime? now}) {
    if (_gemini.isTestMode &&
        hub.controlMode == HubControlMode.ai &&
        hub.hasMac) {
      return HubVisualStatus.aiConnected;
    }
    return hub.visualStatus(
      now: now,
      aiTimeout: _aiNoDataTimeout,
    );
  }

  void _onStatusTick() {
    final now = DateTime.now();
    bool changed = false;
    for (final hub in _hubs) {
      if (hub.controlMode == HubControlMode.auto) {
        changed = _runAutoCycle(hub, now: now) || changed;
      }
    }
    if (changed) {
      _storage.saveHubs(_hubs);
    }
    notifyListeners();
  }

  bool _runAutoCycle(
    Hub hub, {
    required DateTime now,
    bool forceInit = false,
  }) {
    if (hub.trafficLights.isEmpty) {
      _autoActiveIndexByHub.remove(hub.id);
      _autoNextSwitchAtByHub.remove(hub.id);
      return false;
    }

    int activeIndex = _autoActiveIndexByHub[hub.id] ?? 0;
    activeIndex = activeIndex % hub.trafficLights.length;
    DateTime? nextSwitchAt = _autoNextSwitchAtByHub[hub.id];

    bool changed = false;
    if (forceInit || nextSwitchAt == null) {
      changed = _setAutoStates(hub, activeIndex) || changed;
      final duration = hub.trafficLights[activeIndex].greenDuration.clamp(5, 300);
      nextSwitchAt = now.add(Duration(seconds: duration));
      _autoNextSwitchAtByHub[hub.id] = nextSwitchAt;
      _autoActiveIndexByHub[hub.id] = activeIndex;
      return changed;
    }

    if (!now.isBefore(nextSwitchAt)) {
      activeIndex = (activeIndex + 1) % hub.trafficLights.length;
      changed = _setAutoStates(hub, activeIndex) || changed;
      final duration = hub.trafficLights[activeIndex].greenDuration.clamp(5, 300);
      _autoActiveIndexByHub[hub.id] = activeIndex;
      _autoNextSwitchAtByHub[hub.id] = now.add(Duration(seconds: duration));
    }
    return changed;
  }

  bool _setAutoStates(Hub hub, int activeIndex) {
    var changed = false;
    for (int i = 0; i < hub.trafficLights.length; i++) {
      final target = i == activeIndex
          ? TrafficLightState.green
          : TrafficLightState.red;
      final tl = hub.trafficLights[i];
      if (tl.currentState != target) {
        tl.currentState = target;
        changed = true;
      }
    }
    return changed;
  }

  void _resetHubRuntimeState(
    Hub hub, {
    bool clearAutoCycleState = true,
    bool clearAiNoDataMarker = false,
    bool restartAiNoDataWindow = false,
  }) {
    if (clearAutoCycleState) {
      _autoActiveIndexByHub.remove(hub.id);
      _autoNextSwitchAtByHub.remove(hub.id);
    }
    if (clearAiNoDataMarker) {
      hub.lastPhotoAt = null;
      hub.isOnline = false;
    } else if (restartAiNoDataWindow) {
      hub.lastPhotoAt = DateTime.now();
      hub.isOnline = false;
    }
  }

  void setLinkMode(bool enabled) {
    _isLinkMode = enabled;
    if (!enabled) _pendingLinkSource = null;
    notifyListeners();
  }

  Future<void> selectLinkEndpoint(String hubId, String trafficLightId) async {
    final endpoint = LinkEndpoint(hubId: hubId, trafficLightId: trafficLightId);
    if (_pendingLinkSource == null) {
      _pendingLinkSource = endpoint;
      notifyListeners();
      return;
    }
    final source = _pendingLinkSource!;
    if (source.hubId == endpoint.hubId &&
        source.trafficLightId == endpoint.trafficLightId) {
      _pendingLinkSource = null;
      notifyListeners();
      return;
    }
    final srcHub = _hubs.where((h) => h.id == source.hubId).firstOrNull;
    if (srcHub == null) {
      _pendingLinkSource = null;
      notifyListeners();
      return;
    }
    final exists = _outgoingLinksForHub(source.hubId).any(
      (l) =>
          l.fromTrafficLightId == source.trafficLightId &&
          l.toHubId == endpoint.hubId &&
          l.toTrafficLightId == endpoint.trafficLightId,
    );
    if (!exists) {
      final link = TrafficLink(
        id: _uuid.v4(),
        fromHubId: source.hubId,
        fromTrafficLightId: source.trafficLightId,
        toHubId: endpoint.hubId,
        toTrafficLightId: endpoint.trafficLightId,
        createdAt: DateTime.now(),
      );
      _pendingLinkUpserts[link.id] = link;
      _linksById[link.id] = link;
      _applyLinksProjectionToHubs();
      final ok = await _storage.upsertLink(link);
      _pendingLinkUpserts.remove(link.id);
      if (!ok) {
        _linksById.remove(link.id);
        _applyLinksProjectionToHubs();
        _addNotification(
          'Link Persistence Failed',
          'Could not persist link ${link.id}. Retry the action.',
          NotificationSeverity.warning,
        );
      }
      await _persistLegacyLinksForHubIds(
        {link.fromHubId},
        reason: 'create',
      );
      debugPrint(
        '[Link] created ${link.fromHubId}:${link.fromTrafficLightId} -> '
        '${link.toHubId}:${link.toTrafficLightId}',
      );
    }
    _pendingLinkSource = null;
    notifyListeners();
  }

  Future<void> removeLink(String linkId) async {
    final removed = _linksById.remove(linkId);
    if (removed == null) return;
    _pendingLinkDeletes.add(linkId);
    _applyLinksProjectionToHubs();
    debugPrint('[Link] removed id=$linkId');
    final ok = await _storage.deleteLink(linkId);
    _pendingLinkDeletes.remove(linkId);
    if (!ok) {
      _linksById[removed.id] = removed;
      _applyLinksProjectionToHubs();
      _addNotification(
        'Link Persistence Failed',
        'Could not delete link $linkId from DB.',
        NotificationSeverity.warning,
      );
    }
    await _persistLegacyLinksForHubIds({removed.fromHubId}, reason: 'remove');
    notifyListeners();
  }

  Future<void> _persistLegacyLinksForHubIds(
    Set<String> hubIds, {
    required String reason,
  }) async {
    for (final hubId in hubIds) {
      final hub = _hubs.where((h) => h.id == hubId).firstOrNull;
      if (hub == null) continue;
      final links = _outgoingLinksForHub(hubId).length;
      debugPrint(
        '[Link] save-start reason=$reason hub=${hub.id} links=$links',
      );
      final ok = await _storage.saveHubOutgoingLinks(hub.id, _outgoingLinksForHub(hub.id));
      if (!ok) {
        _addNotification(
          'Link Persistence Failed',
          'Could not persist links for ${hub.name}. Retry the action.',
          NotificationSeverity.warning,
        );
      }
      debugPrint(
        '[Link] save-done reason=$reason hub=${hub.id} links=$links ok=$ok',
      );
    }
  }

  List<TrafficLink> _outgoingLinksForHub(String hubId) {
    final links = _linksById.values.where((l) => l.fromHubId == hubId).toList();
    return _normalizeLinks(links);
  }

  void _applyLinksProjectionToHubs() {
    for (final hub in _hubs) {
      hub.outgoingLinks = _outgoingLinksForHub(hub.id);
    }
  }

  void _setLinks(List<TrafficLink> links) {
    _linksById
      ..clear()
      ..addEntries(
        _normalizeLinks(links).map((l) => MapEntry(l.id, l)),
      );
  }

  Set<String> _removeLinksForHubLocal(String hubId) {
    final touched = <String>{};
    final toRemove = _linksById.values
        .where((l) => l.fromHubId == hubId || l.toHubId == hubId)
        .toList(growable: false);
    for (final link in toRemove) {
      touched.add(link.fromHubId);
      _linksById.remove(link.id);
    }
    _applyLinksProjectionToHubs();
    return touched;
  }

  Set<String> _removeLinksForTrafficLightLocal(String hubId, String tlId) {
    final touched = <String>{};
    final toRemove = _linksById.values
        .where(
          (l) =>
              (l.fromHubId == hubId && l.fromTrafficLightId == tlId) ||
              (l.toHubId == hubId && l.toTrafficLightId == tlId),
        )
        .toList(growable: false);
    for (final link in toRemove) {
      touched.add(link.fromHubId);
      _linksById.remove(link.id);
    }
    _applyLinksProjectionToHubs();
    return touched;
  }

  Future<void> _migrateLegacyLinksToCollection() async {
    if (_linksById.isEmpty) return;
    for (final link in _linksById.values) {
      await _storage.upsertLink(link);
    }
    final touchedHubIds = _linksById.values.map((l) => l.fromHubId).toSet();
    await _persistLegacyLinksForHubIds(touchedHubIds, reason: 'migrate-legacy');
  }

  List<TrafficLink> _normalizeLinks(List<TrafficLink> links) {
    final seen = <String>{};
    final unique = <TrafficLink>[];
    for (final l in links) {
      final key =
          '${l.fromHubId}|${l.fromTrafficLightId}|${l.toHubId}|${l.toTrafficLightId}';
      if (!seen.add(key)) continue;
      unique.add(l);
    }
    return unique;
  }

  void _clearInvalidLinkSelection() {
    final pending = _pendingLinkSource;
    if (pending == null) return;
    final hub = _hubs.where((h) => h.id == pending.hubId).firstOrNull;
    if (hub == null ||
        hub.trafficLights.every((tl) => tl.id != pending.trafficLightId)) {
      _pendingLinkSource = null;
    }
  }

  void _syncSafetyStreakState() {
    for (final hub in _hubs) {
      final streak = _nonGreenStreakByHub.putIfAbsent(hub.id, () => {});
      final liveIds = hub.trafficLights.map((tl) => tl.id).toSet();
      streak.removeWhere((id, _) => !liveIds.contains(id));
      for (final tl in hub.trafficLights) {
        streak.putIfAbsent(tl.id, () => 0);
      }
    }
    _nonGreenStreakByHub.removeWhere(
      (hubId, _) => _hubs.every((h) => h.id != hubId),
    );
  }

  List<TrafficDecision> _applySafetyOverride(
    Hub hub,
    List<TrafficDecision> decisions,
  ) {
    if (hub.trafficLights.isEmpty) return decisions;
    _syncSafetyStreakState();
    final streaks = _nonGreenStreakByHub.putIfAbsent(hub.id, () => {});
    final isGreenById = <String, bool>{
      for (final tl in hub.trafficLights) tl.id: false,
    };
    for (final d in decisions) {
      isGreenById[d.trafficLightId] = d.newState == TrafficLightState.green;
    }
    for (final tl in hub.trafficLights) {
      streaks[tl.id] = isGreenById[tl.id] == true ? 0 : (streaks[tl.id] ?? 0) + 1;
    }
    final threshold = hub.trafficLights.length;
    final candidates = hub.trafficLights
        .where((tl) => (streaks[tl.id] ?? 0) > threshold)
        .toList();
    if (candidates.isEmpty) return decisions;
    candidates.sort((a, b) {
      final ai = int.tryParse(a.id);
      final bi = int.tryParse(b.id);
      if (ai != null && bi != null) return ai.compareTo(bi);
      if (ai != null) return -1;
      if (bi != null) return 1;
      return a.id.compareTo(b.id);
    });
    final forced = candidates.first;
    debugPrint(
      '[Safety] override hub=${hub.id} forcedGreen=${forced.id} '
      'streak=${streaks[forced.id]} threshold=$threshold',
    );
    final durationById = {
      for (final d in decisions) d.trafficLightId: d.suggestedGreenDuration,
    };
    final overridden = <TrafficDecision>[];
    for (final tl in hub.trafficLights) {
      overridden.add(
        TrafficDecision(
          trafficLightId: tl.id,
          newState:
              tl.id == forced.id ? TrafficLightState.green : TrafficLightState.red,
          suggestedGreenDuration: durationById[tl.id] ?? tl.greenDuration,
        ),
      );
    }
    streaks[forced.id] = 0;
    return overridden;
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

class LinkEndpoint {
  final String hubId;
  final String trafficLightId;

  const LinkEndpoint({
    required this.hubId,
    required this.trafficLightId,
  });
}
