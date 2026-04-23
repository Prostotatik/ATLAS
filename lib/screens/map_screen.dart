import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import '../models/hub.dart';
import '../providers/app_state.dart';
import '../services/hub_marker_factory.dart';
import '../utils/constants.dart';
import '../widgets/map_3d_view.dart';
import '../widgets/overlays/camera_filter_overlay.dart';
import '../widgets/panels/hub_detail_panel.dart';
import '../widgets/panels/hub_list_panel.dart';
import '../widgets/panels/map_controls_panel.dart';
import '../widgets/panels/notifications_panel.dart';
import '../widgets/status_bar.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const double _linkModeButtonTop = 16;
  static const double _linkModeButtonLeft = 16;
  static const double _hubsPanelTop = 74;

  MapViewType _mapViewType = MapViewType.roadmap;
  LatLng _currentTarget =
      const LatLng(AppDefaults.defaultLat, AppDefaults.defaultLng);
  double _currentZoom = AppDefaults.defaultZoom;
  String? _linkFocusHubId;

  /// Cached per-hub icon + the signature it was rendered for. If the
  /// signature changes (online status toggled, traffic light flipped,
  /// traffic lights added/removed) we async-rebuild and swap the icon
  /// in once the new PNG is ready.
  final Map<String, _HubMarkerIcon> _hubIcons = {};
  final Set<String> _buildingSignatures = {};

  static const _darkMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#0a0e17"}]},
  {"elementType":"labels","stylers":[{"visibility":"off"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"visibility":"on"},{"color":"#1a2332"}]},
  {"featureType":"road","elementType":"geometry.stroke","stylers":[{"visibility":"on"},{"color":"#2a3a4f"}]},
  {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"road","elementType":"labels.text","stylers":[{"visibility":"on"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#8ea0b8"}]},
  {"featureType":"road","elementType":"labels.text.stroke","stylers":[{"color":"#0a0e17"},{"weight":4}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#1d3959"}]},
  {"featureType":"road.highway.controlled_access","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"visibility":"off"}]},
  {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#0a0e17"}]},
  {"featureType":"landscape.man_made","stylers":[{"visibility":"off"}]},
  {"featureType":"landscape.natural","stylers":[{"visibility":"off"}]},
  {"featureType":"poi","stylers":[{"visibility":"off"}]},
  {"featureType":"transit","stylers":[{"visibility":"off"}]},
  {"featureType":"administrative","stylers":[{"visibility":"off"}]},
  {"featureType":"administrative.country","stylers":[{"visibility":"off"}]},
  {"featureType":"administrative.province","stylers":[{"visibility":"off"}]},
  {"featureType":"administrative.locality","stylers":[{"visibility":"off"}]}
]
''';

  static const _cleanSatelliteStyle = '''
[
  {"elementType":"labels","stylers":[{"visibility":"off"}]},
  {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"road","elementType":"labels.text","stylers":[{"visibility":"on"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#ffffff"}]},
  {"featureType":"road","elementType":"labels.text.stroke","stylers":[{"color":"#000000"},{"weight":4}]},
  {"featureType":"landscape","stylers":[{"visibility":"off"}]},
  {"featureType":"water","stylers":[{"visibility":"off"}]},
  {"featureType":"poi","stylers":[{"visibility":"off"}]},
  {"featureType":"transit","stylers":[{"visibility":"off"}]},
  {"featureType":"administrative","stylers":[{"visibility":"off"}]}
]
''';

  bool get _is3d => _mapViewType == MapViewType.satellite3d;

  MapType get _googleMapType => switch (_mapViewType) {
        MapViewType.roadmap => MapType.normal,
        MapViewType.satellite => MapType.satellite,
        MapViewType.terrain => MapType.terrain,
        MapViewType.satellite3d => MapType.satellite,
      };

  String? get _mapStyle => switch (_mapViewType) {
        MapViewType.roadmap => _darkMapStyle,
        MapViewType.terrain => _darkMapStyle,
        MapViewType.satellite => _cleanSatelliteStyle,
        MapViewType.satellite3d => null,
      };

  double _zoomToAltitude(double zoom) {
    return 35200000.0 / pow(2, zoom);
  }

  Set<Marker> _buildMarkers(AppState state) {
    _ensureMarkerIcons(state);
    return state.hubs.map((hub) {
      final icon = _hubIcons[hub.id]?.descriptor ?? BitmapDescriptor.defaultMarker;
      return Marker(
        markerId: MarkerId(hub.id),
        position: LatLng(hub.latitude, hub.longitude),
        infoWindow: InfoWindow(
          title: hub.name,
          snippet:
              '${hub.trafficLightCount} lights · ${state.visualStatusForHub(hub).name}',
        ),
        icon: icon,
        anchor: HubMarkerFactory.anchor,
        onTap: () => _onMarkerTap(hub),
      );
    }).toSet();
  }

  void _ensureMarkerIcons(AppState state) {
    final hubs = state.hubs;
    final liveIds = hubs.map((h) => h.id).toSet();
    _hubIcons.removeWhere((id, _) => !liveIds.contains(id));

    for (final hub in hubs) {
      final status = state.visualStatusForHub(hub);
      final sig = HubMarkerFactory.signature(hub, status);
      final existing = _hubIcons[hub.id];
      if (existing != null && existing.signature == sig) continue;
      final pendingKey = '${hub.id}|$sig';
      if (_buildingSignatures.contains(pendingKey)) continue;
      _buildingSignatures.add(pendingKey);

      HubMarkerFactory.build(hub, status).then((descriptor) {
        if (!mounted) return;
        setState(() {
          _hubIcons[hub.id] = _HubMarkerIcon(sig, descriptor);
          _buildingSignatures.remove(pendingKey);
        });
      });
    }
  }

  void _onMarkerTap(Hub hub) {
    final state = context.read<AppState>();
    if (state.isLinkMode) {
      setState(() {
        _linkFocusHubId = hub.id;
      });
      return;
    }
    state.selectHub(hub);
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => HubDetailPanel(hub: hub),
    );
  }

  void _onCameraMove(CameraPosition position) {
    _currentTarget = position.target;
    if ((_currentZoom - position.zoom).abs() > 0.01) {
      setState(() {
        _currentZoom = position.zoom;
      });
    }
    final state = context.read<AppState>();
    state.updateCursorPosition(
      position.target.latitude,
      position.target.longitude,
      alt: _zoomToAltitude(position.zoom),
      hdg: position.bearing,
    );
  }

  void _onMapTypeChanged(MapViewType type) {
    setState(() {
      _mapViewType = type;
    });
  }

  Set<Circle> _buildLinkSelectionCircles(AppState state) {
    if (!state.isLinkMode || _linkFocusHubId == null) return const {};
    final hub = state.hubs.where((h) => h.id == _linkFocusHubId).firstOrNull;
    if (hub == null) return const {};
    final count = hub.trafficLights.length;
    if (count == 0) return const {};
    final circles = <Circle>{};
    final nodeRadiusMeters = _nodeRadiusMeters();
    final haloRadiusMeters = nodeRadiusMeters * 1.45;
    final orbitMeters = (nodeRadiusMeters * 3.2).clamp(28.0, 120.0);
    final phaseShift = count == 3 ? -pi / 2 : 0.0;
    for (int i = 0; i < count; i++) {
      final tl = hub.trafficLights[i];
      final pos = _offsetAroundHub(
        hub,
        i,
        count,
        orbitMeters,
        phaseShift: phaseShift,
      );
      final isPending = state.pendingLinkSource?.hubId == hub.id &&
          state.pendingLinkSource?.trafficLightId == tl.id;
      circles.add(
        Circle(
          circleId: CircleId('link-node-halo-${hub.id}-${tl.id}'),
          center: pos,
          radius: isPending ? haloRadiusMeters * 1.12 : haloRadiusMeters,
          fillColor: isPending
              ? AppColors.accent.withValues(alpha: 0.36)
              : tl.color.withValues(alpha: 0.22),
          strokeColor: isPending
              ? Colors.white.withValues(alpha: 0.95)
              : tl.color.withValues(alpha: 0.45),
          strokeWidth: isPending ? 2 : 1,
          consumeTapEvents: false,
        ),
      );
      circles.add(
        Circle(
          circleId: CircleId('link-node-${hub.id}-${tl.id}'),
          center: pos,
          radius: nodeRadiusMeters,
          fillColor: isPending
              ? tl.color.withValues(alpha: 0.96)
              : tl.color.withValues(alpha: 0.82),
          strokeColor: Colors.white.withValues(alpha: 0.9),
          strokeWidth: isPending ? 3 : 2,
          consumeTapEvents: true,
          onTap: () async => await state.selectLinkEndpoint(hub.id, tl.id),
        ),
      );
    }
    return circles;
  }

  double _nodeRadiusMeters() {
    final metersPerPixel =
        156543.03392 * cos(_currentTarget.latitude * pi / 180) / pow(2, _currentZoom);
    final desiredPixels = 14.0;
    return (desiredPixels * metersPerPixel).clamp(8.0, 220.0);
  }

  LatLng _offsetAroundHub(
    Hub hub,
    int index,
    int count,
    double orbitMeters, {
    double phaseShift = 0.0,
  }) {
    final radius = orbitMeters / 111320.0;
    final angle = (2 * pi * index) / count + phaseShift;
    return LatLng(
      hub.latitude + radius * sin(angle),
      hub.longitude + radius * cos(angle),
    );
  }

  Set<Polyline> _buildLinkPolylines(AppState state) {
    if (!state.isLinkMode) return const {};
    final byHub = {for (final h in state.hubs) h.id: h};
    final links = state.trafficLinks;
    final buckets = <String, List<dynamic>>{};
    for (final l in links) {
      final key = '${l.fromHubId}>${l.toHubId}';
      (buckets[key] ??= []).add(l);
    }
    final polylines = <Polyline>{};
    for (final l in links) {
      final fromHub = byHub[l.fromHubId];
      final toHub = byHub[l.toHubId];
      if (fromHub == null || toHub == null) continue;
      final dirKey = '${l.fromHubId}>${l.toHubId}';
      final revKey = '${l.toHubId}>${l.fromHubId}';
      final dirLinks = buckets[dirKey] ?? const [];
      final reverseLinks = buckets[revKey] ?? const [];
      final dirIndex = dirLinks.indexWhere((x) => x.id == l.id);
      final dirCount = dirLinks.length;
      final hasReverse = links.any((r) =>
          r.fromHubId == l.toHubId &&
          r.toHubId == l.fromHubId);
      final slotOffset = _laneSlotOffset(dirIndex, dirCount);
      // Keep curvature sign independent from direction:
      // reverse-direction lines then naturally mirror instead of overlap.
      final laneSpread = slotOffset * 0.00012;
      final baseCurve = hasReverse ? 0.00024 : 0.0;
      final curvature = baseCurve + laneSpread;
      final points = _linkPath(
        fromHub,
        toHub,
        curvature: curvature,
        straight: !hasReverse && reverseLinks.isEmpty && dirCount == 1,
      );
      polylines.add(
        Polyline(
          polylineId: PolylineId('link-${l.id}'),
          points: points,
          color: AppColors.accent,
          width: 4,
          geodesic: true,
          consumeTapEvents: true,
          zIndex: 20,
        ),
      );
    }
    return polylines;
  }

  double _laneSlotOffset(int index, int count) {
    if (count <= 1) return 0.0;
    // Symmetric slot layout:
    // 2 -> [-1, +1], 3 -> [-1, 0, +1], 4 -> [-3, -1, +1, +3], etc.
    return (2 * index - (count - 1)).toDouble();
  }

  List<LatLng> _linkPath(
    Hub from,
    Hub to, {
    required double curvature,
    required bool straight,
  }) {
    if (straight) {
      return [
        LatLng(from.latitude, from.longitude),
        LatLng(to.latitude, to.longitude),
      ];
    }
    final midLat = (from.latitude + to.latitude) / 2;
    final midLng = (from.longitude + to.longitude) / 2;
    final dx = to.longitude - from.longitude;
    final dy = to.latitude - from.latitude;
    final len = sqrt(dx * dx + dy * dy);
    if (len < 0.000001) {
      return [
        LatLng(from.latitude, from.longitude),
        LatLng(to.latitude, to.longitude),
      ];
    }
    final nx = -dy / len;
    final ny = dx / len;
    final ctrl = LatLng(midLat + ny * curvature, midLng + nx * curvature);
    return [
      LatLng(from.latitude, from.longitude),
      ctrl,
      LatLng(to.latitude, to.longitude),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Consumer<AppState>(
        builder: (context, state, _) {
          final markers = _buildMarkers(state);
          final circles = _buildLinkSelectionCircles(state);
          final polylines = _buildLinkPolylines(state);
          return Stack(
            children: [
              if (_is3d)
                Map3DView(
                  latitude: _currentTarget.latitude,
                  longitude: _currentTarget.longitude,
                )
              else
                _buildMap(markers, circles: circles, polylines: polylines),
              const CameraFilterOverlay(),
              const HubListPanel(initialY: _hubsPanelTop),
              MapControlsPanel(
                currentType: _mapViewType,
                onTypeChanged: _onMapTypeChanged,
              ),
              const NotificationsPanel(),
              Positioned(
                top: _linkModeButtonTop,
                left: _linkModeButtonLeft,
                child: _buildLinkModeButton(state),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: StatusBar(),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLinkModeButton(AppState state) {
    return ElevatedButton.icon(
      onPressed: () {
        state.setLinkMode(!state.isLinkMode);
        setState(() {
          _linkFocusHubId = null;
        });
      },
      icon: Icon(
        state.isLinkMode ? Icons.link_off : Icons.link,
        size: 16,
      ),
      label: Text(state.isLinkMode ? 'Exit Link Mode' : 'Link Mode'),
      style: ElevatedButton.styleFrom(
        backgroundColor: state.isLinkMode ? AppColors.accent : AppColors.surface,
      ),
    );
  }

  Widget _buildMap(
    Set<Marker> markers, {
    Set<Circle> circles = const {},
    Set<Polyline> polylines = const {},
  }) {
    return GoogleMap(
      initialCameraPosition: const CameraPosition(
        target: LatLng(AppDefaults.defaultLat, AppDefaults.defaultLng),
        zoom: AppDefaults.defaultZoom,
      ),
      mapType: _googleMapType,
      markers: markers,
      circles: circles,
      polylines: polylines,
      onCameraMove: _onCameraMove,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      compassEnabled: false,
      style: _mapStyle,
      padding: const EdgeInsets.only(bottom: 32),
      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
        Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
      },
    );
  }
}

class _HubMarkerIcon {
  final String signature;
  final BitmapDescriptor descriptor;

  const _HubMarkerIcon(this.signature, this.descriptor);
}
