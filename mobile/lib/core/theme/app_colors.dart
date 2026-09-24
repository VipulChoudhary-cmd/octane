import 'package:flutter/material.dart';

/// Semantic color palette for Octane fuel mapping application.
class AppColors {
  // Brand colors
  static const Color primary = Color(0xFFFF5722); // High-octane vibrant flame orange
  static const Color primaryDark = Color(0xFFE64A19);
  static const Color primaryLight = Color(0xFFFF8A65);
  static const Color secondary = Color(0xFF1E293B); // Deep slate navy
  static const Color accent = Color(0xFF0284C7); // Electric sky blue

  // Fuel Availability Status
  static const Color statusAvailable = Color(0xFF10B981); // Emerald green
  static const Color statusLimited = Color(0xFFF59E0B);   // Amber yellow
  static const Color statusUnavailable = Color(0xFFEF4444); // Crimson red
  static const Color statusUnknown = Color(0xFF9CA3AF);     // Slate gray

  // Verification Status Colors
  static const Color verificationVerified = Color(0xFF059669);
  static const Color verificationPossible = Color(0xFFD97706);
  static const Color verificationMismatch = Color(0xFFDC2626);

  // Surface and Background (Dark Mode default for map-first GIS apps)
  static const Color darkBackground = Color(0xFF0F172A);
  static const Color darkSurface = Color(0xFF1E293B);
  static const Color darkCard = Color(0xFF334155);

  // Surface and Background (Light Mode)
  static const Color lightBackground = Color(0xFFF8FAFC);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightCard = Color(0xFFF1F5F9);
}
