import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// "Lavender": a soft lavender ground, white rounded cards, the brand violet
/// as the accent (primary actions get a light violet gradient) and a dark
/// floating navigation bar. Extra tokens that have no ColorScheme role live
/// in [AppColors].
abstract final class AppTheme {
  // Brand violet – the accent
  static const accent = Color(0xFF7925B8);
  static const accentBright = Color(0xFF9B4DDB);
  static const accentOnDark = Color(0xFFD2A8F5);
  static const accentSoft = Color(0xFFEFE3FB);

  // Text
  static const ink = Color(0xFF1E1A26);

  /// Left/right margin between the screen edge and its content (cards,
  /// lists, forms).
  static const screenGutter = 8.0;

  // Primary action gradient (GradientButton, center "add" button, active
  // calendar day): a light lift of the accent into the accent itself.
  static const gradientAccent = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentBright, accent],
  );

  // Kept for callers that still ask for the "button" gradient.
  static const gradientButton = gradientAccent;

  // App background – light mode: soft lavender
  static const gradientLight = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFF5F3F9), Color(0xFFF8F7FB)],
  );

  // App background – dark mode: near-black with a violet tint
  static const gradientDark = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF17141D), Color(0xFF0E0C12)],
  );

  static ThemeData get light => _build(
        brightness: Brightness.light,
        colors: AppColors.light,
        scheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.light,
        ).copyWith(
          primary: accent,
          onPrimary: Colors.white,
          primaryContainer: accentSoft,
          onPrimaryContainer: const Color(0xFF4A1580),
          secondary: accent,
          onSecondary: Colors.white,
          secondaryContainer: accentSoft,
          onSecondaryContainer: const Color(0xFF4A1580),
          tertiary: accent,
          onTertiary: Colors.white,
          surface: Colors.white,
          onSurface: ink,
          onSurfaceVariant: const Color(0xFF6B6478),
          surfaceContainerHighest: const Color(0xFFE9E5F0),
          outline: const Color(0xFF6B6478),
          outlineVariant: const Color(0xFFDCD6E6),
          error: const Color(0xFFA3261E),
          errorContainer: const Color(0xFFFCE8E6),
          onErrorContainer: const Color(0xFFA3261E),
        ),
      );

  static ThemeData get dark => _build(
        brightness: Brightness.dark,
        colors: AppColors.dark,
        scheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: accentOnDark,
          onPrimary: const Color(0xFF1A0630),
          primaryContainer: const Color(0xFF33184F),
          onPrimaryContainer: accentOnDark,
          secondary: accentOnDark,
          onSecondary: const Color(0xFF1A0630),
          secondaryContainer: const Color(0xFF33184F),
          onSecondaryContainer: accentOnDark,
          tertiary: accentOnDark,
          onTertiary: const Color(0xFF1A0630),
          surface: const Color(0xFF221E2A),
          onSurface: const Color(0xFFEEEAF4),
          onSurfaceVariant: const Color(0xFFB3ACC0),
          surfaceContainerHighest: const Color(0xFF2B2634),
          outline: const Color(0xFFB3ACC0),
          outlineVariant: const Color(0xFF3D3748),
          error: const Color(0xFFFFB4AB),
          errorContainer: const Color(0xFF4A1A17),
          onErrorContainer: const Color(0xFFFFB4AB),
        ),
      );

  static ThemeData _build({
    required Brightness brightness,
    required ColorScheme scheme,
    required AppColors colors,
  }) {
    final isLight = brightness == Brightness.light;
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    );
    // base.textTheme carries colours only – sizes are merged in later by the
    // Theme widget, so styles derived here (app bar / dialog titles) would
    // fall back to 14 px. Merge the M3 geometry in first.
    final textTheme = GoogleFonts.plusJakartaSansTextTheme(
      Typography.englishLike2021.merge(base.textTheme),
    ).apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: colors.outlineSoft, width: 1.5),
    );

    return base.copyWith(
      textTheme: textTheme,
      extensions: [colors],
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: scheme.onSurface,
        ),
        // Transparent app bars made Flutter assume a dark background and
        // pick white status-bar icons – unreadable on the light ground.
        systemOverlayStyle:
            isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        shape: const CircleBorder(),
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(double.infinity, 52),
          textStyle: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(color: colors.line, space: 1),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.onSurface,
        unselectedLabelColor: scheme.onSurfaceVariant,
        labelStyle: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle:
            textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: scheme.onSurface,
        ),
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
          height: 1.4,
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle:
              textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      // Calendar pop-up: white sheet like the dialogs, no M3 tint.
      datePickerTheme: DatePickerThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        headerHeadlineStyle:
            textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        dayStyle: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        cancelButtonStyle: TextButton.styleFrom(
          textStyle:
              textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        confirmButtonStyle: TextButton.styleFrom(
          textStyle:
              textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? ink : const Color(0xFF2E2938),
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      splashColor: scheme.primary.withValues(alpha: 0.08),
      highlightColor: scheme.primary.withValues(alpha: 0.05),
    );
  }
}

/// Design tokens without a ColorScheme role.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.ground,
    required this.line,
    required this.track,
    required this.outlineSoft,
    required this.dangerFg,
    required this.dangerBg,
    required this.navBg,
    required this.navIcon,
    required this.navActiveBg,
    required this.navActiveIcon,
  });

  /// Solid page background (matches the top of the app gradient) for
  /// surfaces that must blend into it, e.g. the sheet under a pet photo.
  final Color ground;

  /// Hairline separators inside cards.
  final Color line;

  /// Background of segmented controls and inactive pills.
  final Color track;

  /// Borders of inputs and outlined icon buttons.
  final Color outlineSoft;

  /// Overdue text and badges.
  final Color dangerFg;
  final Color dangerBg;

  /// The floating bottom navigation bar.
  final Color navBg;
  final Color navIcon;
  final Color navActiveBg;
  final Color navActiveIcon;

  static const light = AppColors(
    ground: Color(0xFFF5F3F9),
    line: Color(0xFFEFECF4),
    track: Color(0xFFE9E5F0),
    outlineSoft: Color(0xFFDCD6E6),
    dangerFg: Color(0xFFA3261E),
    dangerBg: Color(0xFFFCE8E6),
    navBg: Color(0xFF1E1A26),
    navIcon: Color(0xFFB9B2C6),
    navActiveBg: Color(0x24FFFFFF),
    navActiveIcon: Color(0xFFE2C6F8),
  );

  static const dark = AppColors(
    ground: Color(0xFF17141D),
    line: Color(0xFF2E2938),
    track: Color(0xFF2B2634),
    outlineSoft: Color(0xFF3D3748),
    dangerFg: Color(0xFFFFB4AB),
    dangerBg: Color(0xFF4A1A17),
    navBg: Color(0xFF2B2634),
    navIcon: Color(0xFFA59DB4),
    navActiveBg: Color(0x24FFFFFF),
    navActiveIcon: Color(0xFFE2C6F8),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  AppColors copyWith({
    Color? ground,
    Color? line,
    Color? track,
    Color? outlineSoft,
    Color? dangerFg,
    Color? dangerBg,
    Color? navBg,
    Color? navIcon,
    Color? navActiveBg,
    Color? navActiveIcon,
  }) =>
      AppColors(
        ground: ground ?? this.ground,
        line: line ?? this.line,
        track: track ?? this.track,
        outlineSoft: outlineSoft ?? this.outlineSoft,
        dangerFg: dangerFg ?? this.dangerFg,
        dangerBg: dangerBg ?? this.dangerBg,
        navBg: navBg ?? this.navBg,
        navIcon: navIcon ?? this.navIcon,
        navActiveBg: navActiveBg ?? this.navActiveBg,
        navActiveIcon: navActiveIcon ?? this.navActiveIcon,
      );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      ground: Color.lerp(ground, other.ground, t)!,
      line: Color.lerp(line, other.line, t)!,
      track: Color.lerp(track, other.track, t)!,
      outlineSoft: Color.lerp(outlineSoft, other.outlineSoft, t)!,
      dangerFg: Color.lerp(dangerFg, other.dangerFg, t)!,
      dangerBg: Color.lerp(dangerBg, other.dangerBg, t)!,
      navBg: Color.lerp(navBg, other.navBg, t)!,
      navIcon: Color.lerp(navIcon, other.navIcon, t)!,
      navActiveBg: Color.lerp(navActiveBg, other.navActiveBg, t)!,
      navActiveIcon: Color.lerp(navActiveIcon, other.navActiveIcon, t)!,
    );
  }
}
