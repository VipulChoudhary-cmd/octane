import 'package:flutter/services.dart';

/// Uses only an installed offline English Android voice. Never changes volume.
class NavigationVoice {
  static const _channel = MethodChannel('octane/navigation');
  Future<bool> initialize() async {
    try {
      return await _channel
              .invokeMethod<bool>('initialize')
              .timeout(const Duration(seconds: 8)) ??
          false;
    } catch (_) {
      await shutdown();
      return false;
    }
  }

  Future<bool> speak(String text) async {
    try {
      return await _channel.invokeMethod<bool>('speak', {'text': text}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() => _quiet('stop');
  Future<void> shutdown() => _quiet('shutdown');
  Future<void> keepAwake(bool enabled) =>
      _quiet('keepAwake', {'enabled': enabled});
  Future<void> _quiet(String method, [Map<String, dynamic>? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (_) {}
  }
}
