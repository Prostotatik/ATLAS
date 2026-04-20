import 'dart:js_interop';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;
import 'dart:ui_web' as ui_web;

class Map3DView extends StatefulWidget {
  final double latitude;
  final double longitude;

  const Map3DView({
    super.key,
    required this.latitude,
    required this.longitude,
  });

  @override
  State<Map3DView> createState() => _Map3DViewState();
}

@JS('createMap3D')
external void _createMap3D(
  String elementId,
  double lat,
  double lng,
  double heading,
  double tilt,
  double range,
);

@JS('destroyMap3D')
external void _destroyMap3D(String elementId);

class _Map3DViewState extends State<Map3DView> {
  static const _viewType = 'atlas-map-3d';
  static bool _registered = false;
  late final String _containerId;
  Timer? _initRetryTimer;
  int _initAttempts = 0;

  @override
  void initState() {
    super.initState();
    _containerId = 'map3d-container-${DateTime.now().microsecondsSinceEpoch}';
    if (!_registered) {
      ui_web.platformViewRegistry.registerViewFactory(
        _viewType,
        (int viewId, {Object? params}) {
          final div = web.document.createElement('div') as web.HTMLDivElement;
          final id = params as String? ?? 'map3d-container';
          div.id = id;
          div.style.width = '100%';
          div.style.height = '100%';
          return div;
        },
      );
      _registered = true;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => _init3DMap());
  }

  void _init3DMap() {
    if (!mounted || _initAttempts > 10) return;
    _initAttempts++;
    final container = web.document.getElementById(_containerId);
    if (container != null) {
      _createMap3D(
        _containerId,
        widget.latitude,
        widget.longitude,
        0,
        60,
        1500,
      );
      return;
    }
    _initRetryTimer?.cancel();
    _initRetryTimer = Timer(const Duration(milliseconds: 120), _init3DMap);
  }

  @override
  void dispose() {
    _initRetryTimer?.cancel();
    _destroyMap3D(_containerId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(
      viewType: _viewType,
      creationParams: _containerId,
    );
  }
}
