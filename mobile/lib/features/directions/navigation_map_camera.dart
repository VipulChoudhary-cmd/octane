import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/features/directions/navigation_controller.dart';

/// Camera browsing is independent of GPS tracking and turn-by-turn guidance.
class NavigationMapCamera {
  bool following = true;
  bool _initialFitPending = true;
  bool _zoomOnNextFix = true;

  void browse() {
    following = false;
    _initialFitPending = false;
  }

  void follow({bool navigationStarted = false}) {
    following = true;
    _initialFitPending = false;
    _zoomOnNextFix = navigationStarted;
  }

  bool takeInitialFit({required bool navigating}) {
    final fit = _initialFitPending && !navigating && following;
    _initialFitPending = false;
    return fit;
  }

  CameraUpdate? forPosition(NavigationState state) {
    if (!following ||
        !state.running ||
        state.guidanceHeld ||
        state.position == null)
      return null;
    if (_zoomOnNextFix) {
      _zoomOnNextFix = false;
      return CameraUpdate.newLatLngZoom(state.position!, 16);
    }
    // Preserve the zoom, bearing and tilt chosen by the user.
    return CameraUpdate.newLatLng(state.position!);
  }
}

Set<Factory<OneSequenceGestureRecognizer>> navigationMapGestures() => {
  Factory<EagerGestureRecognizer>(() => EagerGestureRecognizer()),
};

/// A raw listener observes touches without stealing native map gestures.
class NavigationMapTouchRegion extends StatelessWidget {
  const NavigationMapTouchRegion({
    required this.onBrowse,
    required this.child,
    super.key,
  });
  final VoidCallback onBrowse;
  final Widget child;
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => onBrowse(),
    onPointerSignal: (_) => onBrowse(),
    child: child,
  );
}
