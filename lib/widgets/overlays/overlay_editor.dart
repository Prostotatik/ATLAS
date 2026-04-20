import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/hub.dart';
import '../../models/traffic_light.dart';
import '../../providers/app_state.dart';
import '../../utils/constants.dart';

/// Lets the user draw polygon zones over the hub's latest camera photo.
/// Zones are stored as normalized [0..1] coordinates so they stay correct
/// regardless of the photo resolution; they are later composited onto every
/// new photo before it is sent to Gemini.
class OverlayEditor extends StatefulWidget {
  final Hub hub;

  const OverlayEditor({super.key, required this.hub});

  @override
  State<OverlayEditor> createState() => _OverlayEditorState();
}

class _OverlayEditorState extends State<OverlayEditor> {
  String? _selectedTrafficLightId;
  final Map<String, List<Offset>> _polygons = {};
  List<Offset> _currentPoints = [];
  bool _isDrawing = false;

  ui.Image? _photo;
  Uint8List? _photoBytes;

  @override
  void initState() {
    super.initState();
    for (final tl in widget.hub.trafficLights) {
      if (tl.overlayPoints.isNotEmpty) {
        _polygons[tl.id] = List.from(tl.overlayPoints);
      }
    }
    if (widget.hub.trafficLights.isNotEmpty) {
      _selectedTrafficLightId = widget.hub.trafficLights.first.id;
    }
    _loadPhoto();
  }

  Future<void> _loadPhoto() async {
    final b64 = widget.hub.lastPhotoBase64;
    if (b64 == null || b64.isEmpty) return;
    try {
      final bytes = base64Decode(b64);
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() {
        _photo = frame.image;
        _photoBytes = bytes;
      });
    } catch (_) {
      // ignore — user sees the no-photo hint.
    }
  }

  void _handleTap(Offset normalized) {
    if (_selectedTrafficLightId == null) return;
    setState(() {
      _isDrawing = true;
      _currentPoints.add(normalized);
    });
  }

  void _finishPolygon() {
    if (_selectedTrafficLightId == null || _currentPoints.length < 3) return;
    setState(() {
      _polygons[_selectedTrafficLightId!] = List.from(_currentPoints);
      _currentPoints = [];
      _isDrawing = false;
    });
  }

  void _clearCurrentOverlay() {
    if (_selectedTrafficLightId == null) return;
    setState(() {
      _polygons.remove(_selectedTrafficLightId);
      _currentPoints = [];
      _isDrawing = false;
    });
  }

  void _saveOverlays() {
    final state = context.read<AppState>();
    for (final tl in widget.hub.trafficLights) {
      if (_polygons.containsKey(tl.id)) {
        tl.overlayPoints = _polygons[tl.id]!;
      } else {
        tl.overlayPoints = [];
      }
      state.updateTrafficLight(widget.hub.id, tl);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _buildToolbar(),
          Expanded(child: _buildCanvas()),
          _buildTrafficLightSelector(),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, size: 20),
            onPressed: () => Navigator.of(context).pop(),
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 8),
          const Icon(Icons.layers, size: 18, color: AppColors.accent),
          const SizedBox(width: 10),
          Text(
            'Zone Setup — ${widget.hub.name}',
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          if (_isDrawing)
            TextButton.icon(
              onPressed: _finishPolygon,
              icon: const Icon(Icons.check, size: 16),
              label: const Text('Finish Zone'),
              style:
                  TextButton.styleFrom(foregroundColor: AppColors.success),
            ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: _clearCurrentOverlay,
            icon: const Icon(Icons.clear, size: 16),
            label: const Text('Clear'),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _saveOverlays,
            icon: const Icon(Icons.save, size: 16),
            label: const Text('Save Zones'),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvas() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
        final photoRect = _photo == null
            ? Rect.fromLTWH(0, 0, canvasSize.width, canvasSize.height)
            : _fitRect(
                Size(_photo!.width.toDouble(), _photo!.height.toDouble()),
                canvasSize,
              );

        return GestureDetector(
          onTapDown: (details) {
            final pos = details.localPosition;
            if (!photoRect.contains(pos)) return;
            final nx = (pos.dx - photoRect.left) / photoRect.width;
            final ny = (pos.dy - photoRect.top) / photoRect.height;
            _handleTap(Offset(nx.clamp(0, 1), ny.clamp(0, 1)));
          },
          child: Container(
            color: AppColors.surfaceLight,
            child: CustomPaint(
              size: canvasSize,
              painter: _OverlayPainter(
                photo: _photo,
                photoRect: photoRect,
                trafficLights: widget.hub.trafficLights,
                polygons: _polygons,
                currentPoints: _currentPoints,
                selectedId: _selectedTrafficLightId,
                hasPhotoBytes: _photoBytes != null,
              ),
            ),
          ),
        );
      },
    );
  }

  /// Contain-fit `source` into `container`, centered.
  Rect _fitRect(Size source, Size container) {
    final scale = (container.width / source.width)
        .clamp(0.0, container.height / source.height);
    final w = source.width * scale;
    final h = source.height * scale;
    return Rect.fromLTWH(
      (container.width - w) / 2,
      (container.height - h) / 2,
      w,
      h,
    );
  }

  Widget _buildTrafficLightSelector() {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          const Text(
            'ZONE FOR:',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(width: 16),
          ...widget.hub.trafficLights.map((tl) => _buildTLChip(tl)),
          const Spacer(),
          Text(
            _isDrawing
                ? 'Click to add points · ${_currentPoints.length} points'
                : _photo == null
                    ? 'Waiting for first camera photo from this hub…'
                    : 'Pick a traffic light, click on the photo to draw its zone',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildTLChip(TrafficLight tl) {
    final isSelected = tl.id == _selectedTrafficLightId;
    final hasOverlay = _polygons.containsKey(tl.id);
    return GestureDetector(
      onTap: () {
        setState(() {
          if (_isDrawing) _finishPolygon();
          _selectedTrafficLightId = tl.id;
          _currentPoints = [];
        });
      },
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? tl.color.withValues(alpha: 0.2)
              : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? tl.color : AppColors.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: tl.color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              tl.label,
              style: TextStyle(
                color: isSelected ? tl.color : AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (hasOverlay) ...[
              const SizedBox(width: 6),
              Icon(Icons.check_circle, size: 14, color: tl.color),
            ],
          ],
        ),
      ),
    );
  }
}

class _OverlayPainter extends CustomPainter {
  final ui.Image? photo;
  final Rect photoRect;
  final List<TrafficLight> trafficLights;

  /// Keyed by traffic-light id; points are normalized [0..1] in photo space.
  final Map<String, List<Offset>> polygons;

  /// Normalized [0..1] in photo space.
  final List<Offset> currentPoints;
  final String? selectedId;
  final bool hasPhotoBytes;

  _OverlayPainter({
    required this.photo,
    required this.photoRect,
    required this.trafficLights,
    required this.polygons,
    required this.currentPoints,
    required this.hasPhotoBytes,
    this.selectedId,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (photo != null) {
      final src = Rect.fromLTWH(
          0, 0, photo!.width.toDouble(), photo!.height.toDouble());
      canvas.drawImageRect(photo!, src, photoRect, Paint());
    } else {
      _drawGrid(canvas, size);
      _drawNoPhotoHint(canvas, size);
    }

    for (final tl in trafficLights) {
      final pts = polygons[tl.id];
      if (pts != null) {
        _drawPolygon(canvas, pts, tl.color, tl.id == selectedId);
      }
    }

    if (currentPoints.isNotEmpty && selectedId != null) {
      final color = trafficLights
              .where((tl) => tl.id == selectedId)
              .firstOrNull
              ?.color ??
          Colors.white;
      _drawCurrentPath(canvas, color);
    }
  }

  Offset _denorm(Offset p) => Offset(
        photoRect.left + p.dx * photoRect.width,
        photoRect.top + p.dy * photoRect.height,
      );

  void _drawGrid(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.3)
      ..strokeWidth = 0.5;
    for (double x = 0; x < size.width; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  void _drawPolygon(
      Canvas canvas, List<Offset> normPoints, Color color, bool selected) {
    if (normPoints.length < 3) return;
    final points = normPoints.map(_denorm).toList();

    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..style = PaintingStyle.fill;

    final strokePaint = Paint()
      ..color = color.withValues(alpha: selected ? 0.95 : 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 2.5 : 1.5;

    final path = ui.Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    path.close();

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, strokePaint);

    for (final point in points) {
      canvas.drawCircle(point, 4, Paint()..color = color);
    }
  }

  void _drawCurrentPath(Canvas canvas, Color color) {
    final points = currentPoints.map(_denorm).toList();
    final paint = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    for (int i = 0; i < points.length - 1; i++) {
      canvas.drawLine(points[i], points[i + 1], paint);
    }

    for (final point in points) {
      canvas.drawCircle(point, 5, Paint()..color = color);
      canvas.drawCircle(
        point,
        5,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  void _drawNoPhotoHint(Canvas canvas, Size size) {
    final text = hasPhotoBytes
        ? 'Loading photo…'
        : 'No camera photo yet — once the first one arrives you can draw zones here.';
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(color: AppColors.textMuted, fontSize: 14),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout(maxWidth: size.width - 40);
    tp.paint(
      canvas,
      Offset((size.width - tp.width) / 2, (size.height - tp.height) / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) => true;
}
