import 'package:flutter/material.dart';

/// Vibrant modern palette — eye-catching, aligns with web blue (#2563EB)
/// primary #2563EB, accent #06B6D4 (cyan), background #F0F9FF
class AppColors {
  AppColors._();

  // Primary — vibrant blue (aligns with website)
  static const Color primary = Color(0xFF2563EB);
  static const Color primaryDark = Color(0xFF1D4ED8);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color primaryContainer = Color(0xFFDBEAFE);
  static const Color onPrimaryContainer = Color(0xFF1E3A8A);
  static const Color primaryLight = Color(0xFF3B82F6);

  // Sidebar — deep blue-violet (vibrant)
  static const Color sidebar = Color(0xFF1E3A8A);
  static const Color sidebarHover = Color(0xFF1D4ED8);
  static const Color onSidebar = Color(0xFFFFFFFF);
  static const Color onSidebarMuted = Color(0xFFBFDBFE);

  // Background — light blue tint (fresh)
  static const Color background = Color(0xFFF0F9FF);
  static const Color onBackground = Color(0xFF0F172A);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color onSurface = Color(0xFF0F172A);
  static const Color surfaceVariant = Color(0xFFE0F2FE);
  static const Color onSurfaceVariant = Color(0xFF0369A1);
  static const Color surfaceContainerLow = Color(0xFFE0F2FE);

  // Text
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF334155);
  static const Color textMuted = Color(0xFF64748B);

  // Border
  static const Color border = Color(0xFFBFDBFE);
  static const Color borderLight = Color(0xFFE0F2FE);
  static const Color outline = Color(0xFFBFDBFE);
  static const Color outlineVariant = Color(0xFFE0F2FE);

  // Tertiary / Accent — cyan vibrant
  static const Color tertiary = Color(0xFF06B6D4);
  static const Color onTertiary = Color(0xFFFFFFFF);
  static const Color tertiaryContainer = Color(0xFFCFFAFE);

  // Status — vibrant
  static const Color success = Color(0xFF16A34A);
  static const Color onSuccess = Color(0xFFFFFFFF);
  static const Color successContainer = Color(0xFFDCFCE7);
  static const Color warning = Color(0xFFF97316);
  static const Color onWarning = Color(0xFFFFFFFF);
  static const Color warningContainer = Color(0xFFFFEDD5);
  static const Color danger = Color(0xFFEF4444);
  static const Color error = Color(0xFFEF4444);
  static const Color onError = Color(0xFFFFFFFF);
  static const Color errorContainer = Color(0xFFFEE2E2);
  static const Color info = Color(0xFF0EA5E9);

  // Legacy aliases (agar kode lama tidak pecah)
  static const Color secondary = success;
  static const Color onSecondary = onSuccess;
  static const Color secondaryContainer = successContainer;
  static const Color onSecondaryContainer = Color(0xFF14532D);
  static const Color tertiaryContainerLegacy = tertiaryContainer;
  static const Color pending = warning;
  static const Color completed = success;
  static const Color cancelled = danger;

  // Dark theme — navy tetap, surface gelap kebiruan
  static const Color darkBackground = Color(0xFF0F172A);
  static const Color darkSurface = Color(0xFF1E293B);
  static const Color darkSurfaceVariant = Color(0xFF334155);
  static const Color darkOnBackground = Color(0xFFF1F5F9);
  static const Color darkOnSurface = Color(0xFFF1F5F9);
  static const Color darkOutline = Color(0xFF334155);
  static const Color darkBorder = Color(0xFF334155);
}
