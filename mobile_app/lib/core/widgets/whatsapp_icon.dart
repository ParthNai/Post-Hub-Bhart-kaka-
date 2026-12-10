import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Vector WhatsApp icon rendered with a [CustomPainter] matching the official
/// WhatsApp green badge, white speech-bubble outline, and white phone handset.
class WhatsAppIcon extends StatelessWidget {
  const WhatsAppIcon({
    super.key,
    this.size = 36.0,
    this.backgroundColor = const Color(0xFF25D366),
    this.foregroundColor = Colors.white,
    this.showShadow = false,
  });

  final double size;
  final Color backgroundColor;
  final Color foregroundColor;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: backgroundColor,
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: backgroundColor.withValues(alpha: 0.28),
                  blurRadius: 6.0,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: CustomPaint(
        size: Size.square(size),
        painter: _WhatsAppGlyphPainter(foregroundColor: foregroundColor),
      ),
    );
  }
}

class _WhatsAppGlyphPainter extends CustomPainter {
  const _WhatsAppGlyphPainter({required this.foregroundColor});

  final Color foregroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    final center = Offset(12.35 * s, 11.45 * s);
    final radius = 7.2 * s;

    // 1. Speech bubble outline with characteristic bottom-left tail
    final bubblePaint = Paint()
      ..color = foregroundColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65 * s
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    const startRad = 148.0 * math.pi / 180.0;
    const sweepRad = 328.0 * math.pi / 180.0;

    final bubblePath = Path()
      ..arcTo(
        Rect.fromCircle(center: center, radius: radius),
        startRad,
        sweepRad,
        false,
      )
      ..lineTo(4.75 * s, 19.15 * s)
      ..close();

    canvas.drawPath(bubblePath, bubblePaint);

    // 2. Classic angled telephone handset inside the bubble
    final phonePaint = Paint()
      ..color = foregroundColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final phonePath = Path()
      ..moveTo(8.15 * s, 8.35 * s)
      ..quadraticBezierTo(8.30 * s, 7.45 * s, 9.15 * s, 7.35 * s)
      ..lineTo(9.85 * s, 7.35 * s)
      ..quadraticBezierTo(10.15 * s, 7.35 * s, 10.30 * s, 7.70 * s)
      ..lineTo(10.90 * s, 9.20 * s)
      ..quadraticBezierTo(11.05 * s, 9.55 * s, 10.80 * s, 9.85 * s)
      ..lineTo(10.35 * s, 10.35 * s)
      ..quadraticBezierTo(11.35 * s, 12.25 * s, 13.45 * s, 13.25 * s)
      ..lineTo(13.95 * s, 12.80 * s)
      ..quadraticBezierTo(14.25 * s, 12.55 * s, 14.60 * s, 12.70 * s)
      ..lineTo(16.10 * s, 13.30 * s)
      ..quadraticBezierTo(16.45 * s, 13.45 * s, 16.45 * s, 13.75 * s)
      ..lineTo(16.45 * s, 14.45 * s)
      ..quadraticBezierTo(16.35 * s, 15.45 * s, 15.25 * s, 15.65 * s)
      ..cubicTo(
        12.25 * s,
        16.05 * s,
        8.35 * s,
        12.55 * s,
        8.15 * s,
        8.35 * s,
      )
      ..close();

    canvas.drawPath(phonePath, phonePaint);
  }

  @override
  bool shouldRepaint(covariant _WhatsAppGlyphPainter oldDelegate) =>
      oldDelegate.foregroundColor != foregroundColor;
}
