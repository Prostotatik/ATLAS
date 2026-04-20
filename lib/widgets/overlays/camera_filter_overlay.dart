import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

class CameraFilterOverlay extends StatefulWidget {
  const CameraFilterOverlay({super.key});

  @override
  State<CameraFilterOverlay> createState() => _CameraFilterOverlayState();
}

class _CameraFilterOverlayState extends State<CameraFilterOverlay> {
  late Timer _timer;
  int _noiseSeed = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 600), (_) {
      setState(() {
        _noiseSeed++;
      });
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: PointerInterceptor(
          intercepting: false,
          child: Stack(
            children: [
              _buildVignette(),
              _buildScanLines(),
              _buildNoise(),
              _buildTopEdgeHighlight(),
              _buildCornerBrackets(),
              _buildTopBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVignette() {
    return Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.center,
            radius: 1.0,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: 0.08),
              Colors.black.withValues(alpha: 0.4),
              Colors.black.withValues(alpha: 0.75),
              Colors.black.withValues(alpha: 0.92),
            ],
            stops: const [0.0, 0.3, 0.6, 0.82, 1.0],
          ),
        ),
      ),
    );
  }

  Widget _buildScanLines() {
    return Positioned.fill(
      child: CustomPaint(painter: _ScanLinePainter()),
    );
  }

  Widget _buildNoise() {
    return Positioned.fill(
      child: CustomPaint(
        painter: _NoisePainter(seed: _noiseSeed),
      ),
    );
  }

  Widget _buildTopEdgeHighlight() {
    return Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.04),
              Colors.transparent,
              Colors.transparent,
            ],
            stops: const [0.0, 0.015, 1.0],
          ),
        ),
      ),
    );
  }

  Widget _buildCornerBrackets() {
    return Stack(
      children: [
        Positioned(top: 46, left: 18, child: _cornerBracket(0)),
        Positioned(top: 46, right: 18, child: _cornerBracket(1)),
        Positioned(bottom: 50, left: 18, child: _cornerBracket(2)),
        Positioned(bottom: 50, right: 18, child: _cornerBracket(3)),
      ],
    );
  }

  Widget _cornerBracket(int corner) {
    return CustomPaint(
      size: const Size(36, 36),
      painter: _CornerBracketPainter(corner),
    );
  }

  Widget _buildTopBar() {
    return Positioned(
      top: 12,
      left: 18,
      right: 18,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              'ATLAS — ADAPTIVE TRAFFIC LIGHT AI SYSTEM',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.5),
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.6,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _ScanLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.07)
      ..strokeWidth = 1;

    for (double y = 0; y < size.height; y += 2) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _NoisePainter extends CustomPainter {
  final int seed;
  _NoisePainter({required this.seed});

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(seed);
    final paint = Paint();
    final count = (size.width * size.height * 0.0005).round();

    for (int i = 0; i < count; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final bright = rng.nextDouble();
      paint.color = Colors.white.withValues(alpha: bright * 0.06);
      canvas.drawCircle(Offset(x, y), 0.5 + rng.nextDouble() * 0.8, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _NoisePainter old) => old.seed != seed;
}

class _CornerBracketPainter extends CustomPainter {
  final int corner;
  _CornerBracketPainter(this.corner);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();
    switch (corner) {
      case 0:
        path.moveTo(0, size.height * 0.4);
        path.lineTo(0, 0);
        path.lineTo(size.width * 0.4, 0);
      case 1:
        path.moveTo(size.width * 0.6, 0);
        path.lineTo(size.width, 0);
        path.lineTo(size.width, size.height * 0.4);
      case 2:
        path.moveTo(0, size.height * 0.6);
        path.lineTo(0, size.height);
        path.lineTo(size.width * 0.4, size.height);
      case 3:
        path.moveTo(size.width * 0.6, size.height);
        path.lineTo(size.width, size.height);
        path.lineTo(size.width, size.height * 0.6);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
