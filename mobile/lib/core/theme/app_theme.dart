import 'package:flutter/material.dart';
import 'package:octane/core/theme/app_colors.dart';

abstract final class Space {
  static const xs = 4.0,
      sm = 8.0,
      md = 12.0,
      lg = 16.0,
      xl = 20.0,
      xxl = 24.0,
      section = 32.0,
      hero = 40.0;
}

abstract final class Design {
  static const radius = Radius.circular(12), card = Radius.circular(16);
  static const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(radius),
  );
  static const smallIcon = 18.0, icon = 24.0, flat = 0.0, raised = 2.0;
  static const wordmark = TextStyle(
    fontFamily: 'Public Sans',
    fontSize: 32,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.2,
  );
  static const status = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
}

abstract final class AppTheme {
  static final lightTheme = _make(false);
  static final darkTheme = _make(true);

  static ThemeData _make(bool dark) {
    final c = AppColors.scheme(dark);
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: c,
      fontFamily: 'Public Sans',
      fontFamilyFallback: const ['Noto Sans', 'Roboto', 'sans-serif'],
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkRipple.splashFactory,
    );
    final t = base.textTheme;
    TextStyle style(double size, FontWeight weight) => t.bodyMedium!.copyWith(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: 0,
      color: c.onSurface,
    );
    final title = style(24, FontWeight.w700);
    final label = style(14, FontWeight.w600);
    final text = t.copyWith(
      headlineSmall: title,
      titleLarge: style(18, FontWeight.w600),
      titleMedium: style(16, FontWeight.w600),
      bodyLarge: style(14, FontWeight.w400),
      bodyMedium: style(14, FontWeight.w400),
      bodySmall: style(13, FontWeight.w400).copyWith(color: c.onSurfaceVariant),
      labelLarge: label,
      labelMedium: style(13, FontWeight.w500),
      labelSmall: style(12, FontWeight.w400),
    );
    final button = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      shape: const WidgetStatePropertyAll(Design.shape),
      textStyle: WidgetStatePropertyAll(label),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
      ),
    );
    const field = OutlineInputBorder(
      borderRadius: BorderRadius.all(Design.radius),
    );
    return base.copyWith(
      scaffoldBackgroundColor: dark ? AppColors.night : AppColors.cloud,
      textTheme: text,
      dividerColor: c.outlineVariant,
      appBarTheme: AppBarThemeData(
        backgroundColor: c.surface,
        foregroundColor: c.onSurface,
        centerTitle: false,
        titleTextStyle: title,
        elevation: Design.flat,
        scrolledUnderElevation: Design.raised,
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: Design.flat,
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.symmetric(vertical: Space.xs),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Design.card),
          side: BorderSide(color: c.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: button),
      outlinedButtonTheme: OutlinedButtonThemeData(style: button),
      textButtonTheme: TextButtonThemeData(
        style: button.copyWith(
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.sm),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: c.surface,
        border: field,
        enabledBorder: field.copyWith(borderSide: BorderSide(color: c.outline)),
        focusedBorder: field.copyWith(
          borderSide: BorderSide(color: c.primary, width: 2),
        ),
        errorMaxLines: 5,
        contentPadding: const EdgeInsets.all(Space.lg),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.secondaryContainer,
        checkmarkColor: c.primary,
        shape: Design.shape,
        labelStyle: text.labelMedium,
        showCheckmark: true,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        modalBackgroundColor: c.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        titleTextStyle: text.titleLarge,
        shape: Design.shape,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: Design.shape,
        backgroundColor: c.inverseSurface,
        contentTextStyle: text.bodyMedium!.copyWith(color: c.onInverseSurface),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.secondary),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: Design.flat,
        backgroundColor: c.surface,
        indicatorColor: c.secondaryContainer,
        labelTextStyle: WidgetStatePropertyAll(text.labelSmall),
      ),
      listTileTheme: ListTileThemeData(
        titleTextStyle: text.titleMedium,
        subtitleTextStyle: text.bodyMedium!.copyWith(color: c.onSurfaceVariant),
        iconColor: c.primary,
      ),
    );
  }
}
