import 'package:flutter/material.dart';

abstract final class AppColors {
  static const primary = Color(0xff163f34);
  static const accent = Color(0xff168653);
  static const mint = Color(0xff62c99b);
  static const location = Color(0xff397eea);
  static const paper = Color(0xffffffff);
  static const ink = Color(0xff17211d);
  static const night = Color(0xff101614);
  static const cloud = Color(0xfff5f7f6);

  static ColorScheme scheme(bool dark) => ColorScheme.fromSeed(
    seedColor: primary,
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: dark ? mint : primary,
    onPrimary: dark ? night : paper,
    secondary: dark ? mint : const Color(0xff116e45),
    secondaryContainer:
        dark ? const Color(0xff264d3e) : const Color(0xffd8f3e5),
    onSecondaryContainer: dark ? const Color(0xffcaf8df) : primary,
    surface: dark ? const Color(0xff1a2420) : paper,
    surfaceContainer: dark ? const Color(0xff24302a) : cloud,
    onSurface: dark ? const Color(0xffedf3ef) : ink,
    onSurfaceVariant: dark ? const Color(0xffa0ada6) : const Color(0xff596861),
    outlineVariant: dark ? const Color(0xff34423a) : const Color(0xffe1e7e3),
    error: Signal.danger.foreground(dark),
  );

  static String hex(Color c) =>
      '#${c.toARGB32().toRadixString(16).substring(2)}';
}

enum Signal {
  positive(AppColors.accent, Color(0xff10623d), Color(0xff86e2b6)),
  danger(Color(0xffd34545), Color(0xff9c262d), Color(0xffffa8a8)),
  caution(Color(0xffd49a29), Color(0xff744b00), Color(0xffffce75)),
  neutral(Color(0xff8b949e), Color(0xff485562), Color(0xffc0ccd7));

  const Signal(this.marker, this.light, this.dark);
  final Color marker, light, dark;
  Color foreground(bool isDark) => isDark ? dark : light;
  Color of(BuildContext context) =>
      foreground(Theme.of(context).brightness == Brightness.dark);
}
