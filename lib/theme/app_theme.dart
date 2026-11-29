import 'package:material_ui/material_ui.dart';

/// Nothing OS / Teenage Engineering-inspired monochrome + red design tokens.
abstract final class AppColors {
  static const Color canvas = Color(0xFF000000);
  static const Color card = Color(0xFF0E0E0E);
  static const Color cardElevated = Color(0xFF161616);
  static const Color hairline = Color(0xFF2A2A2A);
  static const Color hairlineStrong = Color(0xFF3D3D3D);

  /// Single accent hue used sparingly (alerts, active ring, peak dot, active nav).
  static const Color nothingRed = Color(0xFFD71921);

  // Monochrome series tokens (distinguished by brightness & dot density).
  static const Color teal = Color(0xFFFFFFFF); // Primary series / optimal
  static const Color amber = Color(0xFFBDBDBD); // Secondary series
  static const Color coral = Color(0xFFD71921); // Alert / peak / illness watch
  static const Color deepBlue = Color(0xFF8A8A8A); // Muted series / deep
  static const Color lightSlate = Color(0xFF4A4A4A); // Dim / light stage

  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFF8A8A8A);
  static const Color textMuted = Color(0xFF555555);
}

abstract final class AppScale {
  /// Returns `1.0` on mobile (`< 768px`) and scales smoothly up to `1.60` on
  /// wide/fullscreen desktop monitors.
  static double desktopFactor(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w < 768) return 1.0;
    return 1.15 + ((w - 768) / 1100).clamp(0.0, 0.45);
  }
}

abstract final class AppText {
  static TextStyle monoLabel({
    Color color = AppColors.textSecondary,
    double size = 10,
    FontWeight weight = FontWeight.w700,
    double spacing = 1.4,
  }) =>
      TextStyle(
        fontFamily: 'SpaceMono',
        fontFamilyFallback: const ['monospace'],
        color: color,
        fontSize: size,
        fontWeight: weight,
        letterSpacing: spacing,
      );

  static TextStyle heroNumber({
    Color color = AppColors.textPrimary,
    double size = 34,
  }) =>
      TextStyle(
        fontFamily: 'Doto',
        fontFamilyFallback: const ['monospace'],
        color: color,
        fontSize: size,
        fontWeight: FontWeight.w400,
        height: 1.0,
        letterSpacing: 0.4,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle title({
    Color color = AppColors.textPrimary,
    double size = 16,
    FontWeight weight = FontWeight.w700,
  }) =>
      TextStyle(
        fontFamily: 'SpaceGrotesk',
        fontFamilyFallback: const ['sans-serif'],
        color: color,
        fontSize: size,
        fontWeight: weight,
      );
}

ThemeData buildR11mDarkTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: 'SpaceGrotesk',
    fontFamilyFallback: const ['sans-serif'],
    scaffoldBackgroundColor: AppColors.canvas,
    colorScheme: const ColorScheme.dark(
      surface: AppColors.card,
      primary: AppColors.textPrimary,
      secondary: AppColors.textSecondary,
      error: AppColors.nothingRed,
      onSurface: AppColors.textPrimary,
      onPrimary: AppColors.canvas,
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: AppColors.hairline),
      ),
      margin: EdgeInsets.zero,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      foregroundColor: AppColors.textPrimary,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.card,
      indicatorColor: AppColors.cardElevated,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontFamily: 'SpaceMono',
          fontFamilyFallback: const ['monospace'],
          fontSize: 10,
          letterSpacing: 0.8,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? AppColors.textPrimary : AppColors.textSecondary,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          color: selected ? AppColors.nothingRed : AppColors.textSecondary,
          size: 21,
        );
      }),
    ),
    dividerColor: AppColors.hairline,
  );
}

/// Flat industrial dark surface container with 1px hairline border,
/// 24px corner radius, hover state, and keyboard focus ring.
class HairlineCard extends StatelessWidget {
  const HairlineCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color = AppColors.card,
    this.borderColor = AppColors.hairline,
    this.radius = 24,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: padding,
      child: child,
    );
    return Material(
      color: color,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap != null
          ? InkWell(
              onTap: onTap,
              hoverColor: Colors.white.withValues(alpha: 0.04),
              focusColor: Colors.white.withValues(alpha: 0.08),
              splashColor: Colors.white.withValues(alpha: 0.06),
              child: content,
            )
          : content,
    );
  }
}
