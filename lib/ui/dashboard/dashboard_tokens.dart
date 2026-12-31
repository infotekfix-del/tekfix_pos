import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../theme/tek_tokens.dart';

/// Names used by the dashboard, purchase and returns screens.
class DashboardColors {
  DashboardColors._();

  static const Color bg = TekColors.mainBg;
  static const Color surface = TekColors.cardBg;
  static const Color surfaceAlt = TekColors.elevatedSurface;
  static const Color border = TekColors.border;
  static const Color borderHover = Color(0xFF55595F);

  static const Color primaryBlue = TekColors.primary;
  static const Color accent = TekColors.primaryLight;
  static const Color accentSoft = TekColors.primaryLight;
  static const Color accentBg = TekColors.primarySoft;
  static const Color positive = TekColors.success;
  static const Color negative = TekColors.error;
  static const Color caution = TekColors.warning;
  static const Color alertOrange = Color(0xFFD4B73A);
  static const Color alertRed = Color(0xFFD9534F);

  static const Color textWhite = TekColors.textPrimary;
  static const Color textLight = TekColors.textPrimary;
  static const Color textMuted = TekColors.textSecondary;
  static const Color textDarkMuted = TekColors.textMuted;

  static BoxDecoration panel({
    Color? borderColor,
    double borderWidth = 1.0,
    Color? fillColor,
  }) {
    return BoxDecoration(
      color: fillColor ?? surface,
      borderRadius: BorderRadius.circular(TekTheme.radius),
      border: Border.all(color: borderColor ?? border, width: borderWidth),
    );
  }
}

class DashboardTypography {
  DashboardTypography._();

  static const List<String> malayalamFallback = [
    'Noto Sans Malayalam',
    'Roboto',
    'Segoe UI',
    'sans-serif',
  ];

  static TextStyle inter({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.normal,
    Color color = DashboardColors.textWhite,
    double? letterSpacing,
    double? height,
  }) {
    return GoogleFonts.inter(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    ).copyWith(fontFamilyFallback: malayalamFallback);
  }

  static TextStyle poppins({
    double fontSize = 20,
    FontWeight fontWeight = FontWeight.bold,
    Color color = DashboardColors.textWhite,
    double? letterSpacing,
    double? height,
  }) {
    return GoogleFonts.inter(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    ).copyWith(
      fontFamilyFallback: malayalamFallback,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// The line height keeps vowel signs and the chandrakala from being clipped.
  static TextStyle malayalam({
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.normal,
    Color color = DashboardColors.textMuted,
    double height = 1.35,
    double? letterSpacing,
  }) {
    return GoogleFonts.notoSansMalayalam(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }
}
