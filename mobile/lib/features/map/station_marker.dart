import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:octane/core/theme/app_colors.dart';
import 'package:octane/features/stations/fuel_status.dart';
import 'package:octane/features/stations/station.dart';

/// One local sprite per combination, registered once per loaded style.
/// A station with several products has no single availability reading.
abstract final class StationMarker {
  static const normal = .5, selected = .68;
  static Signal? _signal(FuelStation station) =>
      station.fuels.length == 1 ? fuelSignal(station.fuels.single) : null;
  static String keyFor(FuelStation station) =>
      'octane-${station.isEv ? "ev-" : ""}${station.verified}-${_signal(station)?.name ?? "station"}';

  static Future<Uint8List> image(FuelStation station) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(2);
    const center = Offset(24, 24);
    void disc(Offset at, double radius, Color color) =>
        canvas.drawCircle(at, radius, Paint()..color = color);
    void glyph(IconData icon, Offset at, double size, Color color) {
      final painter = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            fontSize: size,
            color: color,
            height: 1,
          ),
        ),
      )..layout();
      painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
      painter.dispose();
    }

    disc(center, 19, AppColors.ink);
    disc(center, 18, AppColors.paper);
    disc(center, 16, AppColors.primary);
    if (!station.verified) disc(center, 14, AppColors.paper);
    glyph(
      station.isEv
          ? Icons.ev_station_rounded
          : station.verified
          ? Icons.local_gas_station_rounded
          : Icons.local_gas_station_outlined,
      center,
      21,
      station.verified ? AppColors.paper : AppColors.primary,
    );
    final signal = _signal(station);
    if (signal != null) {
      const badge = Offset(37, 36);
      disc(badge, 9, AppColors.paper);
      disc(badge, 7.5, signal.foreground(false));
      glyph(
        switch (signal) {
          Signal.positive => Icons.check_rounded,
          Signal.danger => Icons.close_rounded,
          Signal.caution => Icons.priority_high_rounded,
          Signal.neutral => Icons.question_mark_rounded,
        },
        badge,
        13,
        AppColors.paper,
      );
    }
    final picture = recorder.endRecording();
    final raster = await picture.toImage(96, 96);
    picture.dispose();
    try {
      return (await raster.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
    } finally {
      raster.dispose();
    }
  }
}
