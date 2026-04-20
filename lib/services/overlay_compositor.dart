import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/traffic_light.dart';

/// Draws each traffic-light's normalized polygon overlay ([0..1] coords)
/// on top of the raw camera photo and returns the composite as PNG bytes.
///
/// This is what actually gets sent to Gemini — per the plan: "на фото
/// накладывается цветной оверлей и отправляется ИИ".
class OverlayCompositor {
  static Future<Uint8List?> draw({
    required Uint8List photoBytes,
    required List<TrafficLight> trafficLights,
  }) async {
    if (photoBytes.isEmpty) return null;

    try {
      final codec = await ui.instantiateImageCodec(photoBytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final w = image.width;
      final h = image.height;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      );

      canvas.drawImage(image, Offset.zero, Paint());

      for (final tl in trafficLights) {
        if (tl.overlayPoints.length < 3) continue;

        final points = tl.overlayPoints
            .map((p) =>
                Offset(p.dx * w.toDouble(), p.dy * h.toDouble()))
            .toList();

        final path = ui.Path()..moveTo(points.first.dx, points.first.dy);
        for (int i = 1; i < points.length; i++) {
          path.lineTo(points[i].dx, points[i].dy);
        }
        path.close();

        final fill = Paint()
          ..color = tl.color.withValues(alpha: 0.45)
          ..style = PaintingStyle.fill;
        final stroke = Paint()
          ..color = tl.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = (w / 320).clamp(2.0, 6.0);

        canvas.drawPath(path, fill);
        canvas.drawPath(path, stroke);

        // Label the zone with the traffic-light id so Gemini can tie
        // vehicle counts back to the right light.
        final textPainter = TextPainter(
          text: TextSpan(
            text: tl.id,
            style: TextStyle(
              color: Colors.white,
              fontSize: (h / 25).clamp(14.0, 40.0),
              fontWeight: FontWeight.w800,
              shadows: const [
                Shadow(color: Colors.black, blurRadius: 6),
                Shadow(color: Colors.black, blurRadius: 6),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        final centroid = _centroid(points);
        textPainter.paint(
          canvas,
          centroid.translate(
              -textPainter.width / 2, -textPainter.height / 2),
        );
      }

      final picture = recorder.endRecording();
      final composed = await picture.toImage(w, h);
      final data =
          await composed.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      image.dispose();
      composed.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  static Offset _centroid(List<Offset> pts) {
    double sx = 0, sy = 0;
    for (final p in pts) {
      sx += p.dx;
      sy += p.dy;
    }
    return Offset(sx / pts.length, sy / pts.length);
  }
}
