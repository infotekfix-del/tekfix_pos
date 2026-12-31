import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colours for the main app. The dashboard and billing screens have their own
/// token files with the same values.
class TekColors {
  TekColors._();

  static const Color mainBg = Color(0xFFF7F4F0);
  static const Color sidebarBg = Color(0xFFFFFFFF);
  static const Color cardBg = Color(0xFFFFFFFF);
  static const Color elevatedSurface = Color(0xFFF3EEE8);

  static const Color bgMain = mainBg;
  static const Color bgSecondary = sidebarBg;
  static const Color bgCard = cardBg;
  static const Color bgCardHover = elevatedSurface;

  static const Color primary = Color(0xFFC8500F);
  static const Color onPrimary = Color(0xFFFFFFFF); // text on primary
  static const Color primaryBlue = primary;
  static const Color primaryDark = Color(0xFFA8430C);
  static const Color primaryLight = Color(0xFFA8430C); // accent text on light
  // Fills dark enough for white text.
  static const Color successFill = Color(0xFF2F7D4A);
  static const Color errorFill = Color(0xFFC2423E);
  static const Color warningFill = Color(0xFF756512);
  static const Color primarySoft = Color(0xFFFBE8DB); // selected background
  static const Color secondary = primaryLight;
  static const Color secondarySoft = Color(0xFF9A3C08);

  static const Color success = Color(0xFF2A7A45);
  static const Color warning = Color(0xFF7D6200);
  static const Color error = Color(0xFFB93A33);
  static const Color info = Color(0xFF2B62C4);

  static const Color textPrimary = Color(0xFF211C18);
  static const Color textSecondary = Color(0xFF5C534A);
  static const Color textMuted = Color(0xFF756B61); // 4.5:1 on elevatedSurface
  static const Color border = Color(0xFFE4DCD2);
  static const Color borderSubtle = Color(0xFFEEE8E0);
}

class TekTypography {
  TekTypography._();

  static const List<String> malayalamFallback = [
    'Noto Sans Malayalam',
    'Roboto',
    'Segoe UI',
    'sans-serif',
  ];

  static TextStyle get titleLarge => const TextStyle(
        color: TekColors.textPrimary,
        fontSize: 22,
        fontWeight: FontWeight.bold,
        letterSpacing: -0.4,
        fontFamilyFallback: malayalamFallback,
      );

  static TextStyle get titleMedium => const TextStyle(
        color: TekColors.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        fontFamilyFallback: malayalamFallback,
      );

  static TextStyle get bodyPrimary => const TextStyle(
        color: TekColors.textPrimary,
        fontSize: 14,
        fontWeight: FontWeight.normal,
        fontFamilyFallback: malayalamFallback,
      );

  static TextStyle get bodySecondary => const TextStyle(
        color: TekColors.textSecondary,
        fontSize: 13,
        fontWeight: FontWeight.normal,
        height: 1.4,
        fontFamilyFallback: malayalamFallback,
      );

  static TextStyle get caption => const TextStyle(
        color: TekColors.textSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        fontFamilyFallback: malayalamFallback,
      );

  static TextStyle get badge => const TextStyle(
        color: Colors.white,
        fontSize: 11,
        fontWeight: FontWeight.bold,
        fontFamilyFallback: malayalamFallback,
      );

  /// The line height keeps vowel signs and the chandrakala from being clipped.
  static TextStyle malayalam({
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.normal,
    Color color = TekColors.textSecondary,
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

/// Theme for the whole app.
class TekTheme {
  TekTheme._();

  static const double radius = 6;

  static TextTheme _textTheme(TextTheme base) {
    return GoogleFonts.interTextTheme(base)
        .apply(
          bodyColor: TekColors.textPrimary,
          displayColor: TekColors.textPrimary,
          fontFamilyFallback: TekTypography.malayalamFallback,
        );
  }

  static ThemeData get theme {
    final colorScheme = const ColorScheme.light().copyWith(
      primary: TekColors.primary,
      onPrimary: TekColors.onPrimary,
      primaryContainer: TekColors.primarySoft,
      onPrimaryContainer: TekColors.secondarySoft,
      secondary: TekColors.primaryLight,
      onSecondary: TekColors.mainBg,
      tertiary: TekColors.success,
      surface: TekColors.bgCard,
      onSurface: TekColors.textPrimary,
      onSurfaceVariant: TekColors.textSecondary,
      surfaceContainerLowest: TekColors.bgMain,
      surfaceContainerLow: TekColors.bgSecondary,
      surfaceContainer: TekColors.bgCard,
      surfaceContainerHigh: TekColors.elevatedSurface,
      surfaceContainerHighest: TekColors.elevatedSurface,
      outline: TekColors.border,
      outlineVariant: TekColors.borderSubtle,
      error: TekColors.error,
      onError: TekColors.mainBg,
    );

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(4),
      borderSide: const BorderSide(color: TekColors.border, width: 1),
    );

    final base = ThemeData(brightness: Brightness.light, useMaterial3: true);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      fontFamily: GoogleFonts.inter().fontFamily,
      fontFamilyFallback: TekTypography.malayalamFallback,
      textTheme: _textTheme(base.textTheme),
      scaffoldBackgroundColor: TekColors.bgMain,
      canvasColor: TekColors.bgMain,
      cardColor: TekColors.bgCard,
      dividerColor: TekColors.border,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      dividerTheme: const DividerThemeData(
        color: TekColors.border,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: TekColors.bgCard,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: const BorderSide(color: TekColors.border, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: TekColors.bgMain,
        surfaceTintColor: Colors.transparent,
        foregroundColor: TekColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        shape: const Border(
          bottom: BorderSide(color: TekColors.border, width: 1),
        ),
        titleTextStyle: GoogleFonts.inter(
          color: TekColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ).copyWith(fontFamilyFallback: TekTypography.malayalamFallback),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: TekColors.bgSecondary,
        isDense: false,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: inputBorder,
        enabledBorder: inputBorder,
        disabledBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: TekColors.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: TekColors.primaryLight, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: TekColors.error, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: TekColors.error, width: 1.6),
        ),
        hintStyle: const TextStyle(
          color: TekColors.textMuted,
          fontSize: 13,
          fontFamilyFallback: TekTypography.malayalamFallback,
        ),
        labelStyle: const TextStyle(
          color: TekColors.textSecondary,
          fontSize: 13,
          fontFamilyFallback: TekTypography.malayalamFallback,
        ),
        prefixIconColor: TekColors.textSecondary,
        suffixIconColor: TekColors.textSecondary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: TekColors.primary,
          foregroundColor: TekColors.onPrimary,
          disabledBackgroundColor: TekColors.elevatedSurface,
          disabledForegroundColor: TekColors.textMuted,
          elevation: 0,
          minimumSize: const Size(64, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            fontFamilyFallback: TekTypography.malayalamFallback,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: TekColors.primary,
          foregroundColor: TekColors.onPrimary,
          minimumSize: const Size(64, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            fontFamilyFallback: TekTypography.malayalamFallback,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: TekColors.textPrimary,
          side: const BorderSide(color: TekColors.border, width: 1),
          minimumSize: const Size(64, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: TekColors.primaryLight,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: TekColors.textSecondary,
          minimumSize: const Size(40, 40),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: TekColors.primary,
        foregroundColor: TekColors.onPrimary,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: TekColors.bgSecondary,
        selectedColor: TekColors.primarySoft,
        checkmarkColor: TekColors.primaryLight,
        side: const BorderSide(color: TekColors.border),
        labelStyle: const TextStyle(
          color: TekColors.textPrimary,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          fontFamilyFallback: TekTypography.malayalamFallback,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: TekColors.bgCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: const BorderSide(color: TekColors.border),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: TekColors.bgCard,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: TekColors.elevatedSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: const BorderSide(color: TekColors.border),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(TekColors.elevatedSurface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: const BorderSide(color: TekColors.border),
            ),
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: TekColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: TekColors.border),
        ),
        textStyle: const TextStyle(
          color: TekColors.textPrimary,
          fontSize: 12,
          fontFamilyFallback: TekTypography.malayalamFallback,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: TekColors.textSecondary,
        textColor: TekColors.textPrimary,
        shape: shape,
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: TekColors.textPrimary,
        unselectedLabelColor: TekColors.textSecondary,
        indicatorColor: TekColors.primaryLight,
        dividerColor: TekColors.border,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: TekColors.bgSecondary,
        surfaceTintColor: Colors.transparent,
        indicatorColor: TekColors.primarySoft,
        height: 66,
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            fontFamilyFallback: TekTypography.malayalamFallback,
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Colors.white
              : TekColors.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? TekColors.primary
              : TekColors.elevatedSurface,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? TekColors.primary
              : Colors.transparent,
        ),
        side: const BorderSide(color: TekColors.textMuted, width: 1.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: TekColors.primaryLight,
        linearTrackColor: TekColors.elevatedSurface,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          TekColors.textMuted.withValues(alpha: 0.45),
        ),
        radius: const Radius.circular(4),
        thickness: const WidgetStatePropertyAll(6),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF2B2622),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontFamilyFallback: TekTypography.malayalamFallback,
        ),
        actionTextColor: const Color(0xFFF7B27A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: const BorderSide(color: TekColors.border),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
