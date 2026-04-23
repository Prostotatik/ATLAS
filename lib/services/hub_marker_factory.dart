import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../models/hub.dart';
import '../models/traffic_light.dart';
import '../utils/constants.dart';

/// Generates pretty custom marker icons for hubs on the map.
///
/// Each marker is a dark circular badge with a glowing status ring, a
/// small tail pointing at the hub's exact coordinates, and up to four
/// dots inside showing the live state (green / red) of the hub's
/// traffic lights. Offline hubs get a muted look.
///
/// Renders are cached by a signature so moving the camera around or
/// rebuilding the marker set doesn't re-encode PNGs each frame.
class HubMarkerFactory {
  HubMarkerFactory._();

  static final Map<String, BitmapDescriptor> _cache = {};

  // Logical (1x) pin dimensions. We render at 2x for crispness.
  static const double _w = 64;
  static const double _h = 78;
  static const double _scale = 2.5;

  /// Anchor for the generated bitmap — bottom-center so the tail points
  /// at the actual hub coordinates.
  static const Offset anchor = Offset(0.5, 1.0);

  /// Visual signature — two hubs with the same signature render identically.
  static String signature(Hub hub, HubVisualStatus status) {
    final states = hub.trafficLights
        .map((tl) => tl.currentState == TrafficLightState.green ? 'g' : 'r')
        .join();
    return '${status.name}|${hub.trafficLights.length}|$states';
  }

  static Future<BitmapDescriptor> build(Hub hub, HubVisualStatus status) async {
    final key = signature(hub, status);
    final cached = _cache[key];
    if (cached != null) return cached;

    final bytes = await _drawPng(hub, status);
    final descriptor = BitmapDescriptor.bytes(
      bytes,
      imagePixelRatio: _scale,
    );
    _cache[key] = descriptor;
    return descriptor;
  }

  static Future<Uint8List> _drawPng(Hub hub, HubVisualStatus status) async {
    final pxW = (_w * _scale).round();
    final pxH = (_h * _scale).round();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, pxW.toDouble(), pxH.toDouble()),
    );
    canvas.scale(_scale);

    final ringColor = _ringColor(status);
    final glowAlpha = _glowAlpha(status);
    final glowBlur = _glowBlur(status);
    final center = Offset(_w / 2, _w / 2 + 4);
    const double bodyRadius = 22;
    const double ringWidth = 3;

    // Soft drop shadow under the pin.
    canvas.drawCircle(
      center.translate(0, 2),
      bodyRadius + 2,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    // Tail — a small triangle anchoring the pin to the map coordinate.
    final tailTop = center.dy + bodyRadius - 4;
    final tailPath = ui.Path()
      ..moveTo(center.dx - 7, tailTop)
      ..quadraticBezierTo(center.dx, _h - 1, center.dx, _h - 1)
      ..quadraticBezierTo(center.dx, _h - 1, center.dx + 7, tailTop)
      ..close();
    canvas.drawPath(
      tailPath,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.fill,
    );

    // Status-colored outer ring (acts as the visible "online" halo).
    if (glowAlpha > 0) {
      canvas.drawCircle(
        center,
        bodyRadius + 4,
        Paint()
          ..color = ringColor.withValues(alpha: glowAlpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, glowBlur),
      );
    }
    canvas.drawCircle(
      center,
      bodyRadius,
      Paint()..color = ringColor,
    );

    // Dark body.
    canvas.drawCircle(
      center,
      bodyRadius - ringWidth,
      Paint()..color = AppColors.surface,
    );

    // Inner gradient for a bit of depth.
    canvas.drawCircle(
      center,
      bodyRadius - ringWidth,
      Paint()
        ..shader = ui.Gradient.radial(
          center.translate(-4, -6),
          bodyRadius,
          [
            Colors.white.withValues(alpha: 0.08),
            Colors.transparent,
          ],
        ),
    );

    _drawTrafficLightDots(canvas, center, hub.trafficLights);

    final picture = recorder.endRecording();
    final image = await picture.toImage(pxW, pxH);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose();
    image.dispose();
    return data!.buffer.asUint8List();
  }

  static Color _ringColor(HubVisualStatus status) {
    return switch (status) {
      HubVisualStatus.aiConnected => AppColors.accent,
      HubVisualStatus.auto => AppColors.success,
      HubVisualStatus.aiNoData => AppColors.danger,
      HubVisualStatus.noMac => AppColors.textMuted,
    };
  }

  static double _glowAlpha(HubVisualStatus status) {
    return switch (status) {
      HubVisualStatus.aiConnected => 0.6,
      HubVisualStatus.auto => 0.2,
      HubVisualStatus.aiNoData => 0.35,
      HubVisualStatus.noMac => 0,
    };
  }

  static double _glowBlur(HubVisualStatus status) {
    return switch (status) {
      HubVisualStatus.aiConnected => 7,
      HubVisualStatus.auto => 3,
      HubVisualStatus.aiNoData => 4.5,
      HubVisualStatus.noMac => 0,
    };
  }

  static void _drawTrafficLightDots(
    Canvas canvas,
    Offset center,
    List<TrafficLight> tls,
  ) {
    if (tls.isEmpty) {
      _drawHubGlyph(canvas, center);
      return;
    }

    final count = tls.length.clamp(1, 4);
    const dotR = 4.5;
    const gap = 3.0;
    final totalW = count * (dotR * 2) + (count - 1) * gap;
    final startX = center.dx - totalW / 2 + dotR;
    final y = center.dy + (tls.length > 4 ? -1.5 : 0);

    for (int i = 0; i < count; i++) {
      final tl = tls[i];
      final isGreen = tl.currentState == TrafficLightState.green;
      final c = isGreen ? AppColors.success : AppColors.danger;
      final cx = startX + i * (dotR * 2 + gap);
      final p = Offset(cx, y);

      if (isGreen) {
        canvas.drawCircle(
          p,
          dotR + 2,
          Paint()
            ..color = c.withValues(alpha: 0.55)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
        );
      }
      canvas.drawCircle(p, dotR, Paint()..color = c);
      canvas.drawCircle(
        p,
        dotR,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }

    if (tls.length > 4) {
      final tp = TextPainter(
        text: TextSpan(
          text: '+${tls.length - 4}',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 8,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(center.dx - tp.width / 2, center.dy + 4),
      );
    }
  }

  /// Fallback glyph when a hub has no traffic lights configured yet.
  static void _drawHubGlyph(Canvas canvas, Offset center) {
    final glyphPaint = Paint()
      ..color = AppColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 6; i++) {
      final angle = i * math.pi / 3;
      final inner = Offset(
        center.dx + 2 * math.cos(angle),
        center.dy + 2 * math.sin(angle),
      );
      final outer = Offset(
        center.dx + 8 * math.cos(angle),
        center.dy + 8 * math.sin(angle),
      );
      canvas.drawLine(inner, outer, glyphPaint);
    }
    canvas.drawCircle(
      center,
      2.6,
      Paint()..color = AppColors.accent,
    );
  }
}
