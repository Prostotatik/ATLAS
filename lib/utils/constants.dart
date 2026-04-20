import 'package:flutter/material.dart';

class AppColors {
  static const background = Color(0xFF0A0E17);
  static const surface = Color(0xFF111827);
  static const surfaceLight = Color(0xFF1F2937);
  static const border = Color(0xFF374151);
  static const borderLight = Color(0xFF4B5563);
  static const accent = Color(0xFF3B82F6);
  static const accentGlow = Color(0x403B82F6);
  static const success = Color(0xFF10B981);
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFEF4444);
  static const textPrimary = Color(0xFFE5E7EB);
  static const textSecondary = Color(0xFF9CA3AF);
  static const textMuted = Color(0xFF6B7280);
  static const panelBackground = Color(0xE6111827);
  static const panelBorder = Color(0xFF1E293B);
  static const statusBarBackground = Color(0xF0000000);
}

class AppDefaults {
  static const double defaultLat = 3.1390;
  static const double defaultLng = 101.6869;
  static const double defaultZoom = 14.0;
  static const int defaultUpdateInterval = 30;
}

class TrafficLightColors {
  static const List<Color> palette = [
    Color(0xFFEF4444),
    Color(0xFF3B82F6),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
    Color(0xFF06B6D4),
    Color(0xFFF97316),
  ];

  static Color getColor(int index) => palette[index % palette.length];
}
