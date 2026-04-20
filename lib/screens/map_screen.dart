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
  MapViewType _mapViewType = MapViewType.roadmap;
  LatLng _currentTarget =
      const LatLng(AppDefaults.defaultLat, AppDefaults.defaultLng);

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
    _ensureMarkerIcons(state.hubs);
    return state.hubs.map((hub) {
      final icon = _hubIcons[hub.id]?.descriptor ?? BitmapDescriptor.defaultMarker;
      return Marker(
        markerId: MarkerId(hub.id),
        position: LatLng(hub.latitude, hub.longitude),
        infoWindow: InfoWindow(
          title: hub.name,
          snippet:
              '${hub.trafficLightCount} lights · ${hub.isOnline ? "Online" : "Offline"}',
        ),
        icon: icon,
        anchor: HubMarkerFactory.anchor,
        onTap: () => _onMarkerTap(hub),
      );
    }).toSet();
  }

  void _ensureMarkerIcons(List<Hub> hubs) {
    final liveIds = hubs.map((h) => h.id).toSet();
    _hubIcons.removeWhere((id, _) => !liveIds.contains(id));

    for (final hub in hubs) {
      final sig = HubMarkerFactory.signature(hub);
      final existing = _hubIcons[hub.id];
      if (existing != null && existing.signature == sig) continue;
      final pendingKey = '${hub.id}|$sig';
      if (_buildingSignatures.contains(pendingKey)) continue;
      _buildingSignatures.add(pendingKey);

      HubMarkerFactory.build(hub).then((descriptor) {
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
    state.selectHub(hub);
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => HubDetailPanel(hub: hub),
    );
  }

  void _onCameraMove(CameraPosition position) {
    _currentTarget = position.target;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Consumer<AppState>(
        builder: (context, state, _) {
          final markers = _buildMarkers(state);
          return Stack(
            children: [
              if (_is3d)
                Map3DView(
                  latitude: _currentTarget.latitude,
                  longitude: _currentTarget.longitude,
                )
              else
                _buildMap(markers),
              const CameraFilterOverlay(),
              const HubListPanel(),
              MapControlsPanel(
                currentType: _mapViewType,
                onTypeChanged: _onMapTypeChanged,
              ),
              const NotificationsPanel(),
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

  Widget _buildMap(Set<Marker> markers) {
    return GoogleMap(
      initialCameraPosition: const CameraPosition(
        target: LatLng(AppDefaults.defaultLat, AppDefaults.defaultLng),
        zoom: AppDefaults.defaultZoom,
      ),
      mapType: _googleMapType,
      markers: markers,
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
