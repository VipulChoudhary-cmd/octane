import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/features/directions/navigation_controller.dart';
import 'package:octane/features/directions/navigation_map_camera.dart';

NavigationState fix({
  LatLng position = const LatLng(19, 73),
  bool held = false,
}) => NavigationState(
  phase: NavigationPhase.navigating,
  position: position,
  guidanceHeld: held,
);

class TestMapSurfaceController extends PlatformViewController {
  final events = <PointerEvent>[];
  @override
  int get viewId => 123;
  @override
  Future<void> dispatchPointerEvent(PointerEvent event) async {
    events.add(event);
  }

  @override
  Future<void> dispose() async {}
  @override
  Future<void> clearFocus() async {}
}

void main() {
  test('GPS updates stop moving the camera after the user browses the map', () {
    final camera = NavigationMapCamera();
    expect(camera.forPosition(fix()), isNotNull);
    camera.browse();
    for (var i = 1; i <= 5; i++) {
      expect(
        camera.forPosition(fix(position: LatLng(19 + i * .001, 73))),
        isNull,
      );
    }
    expect(camera.following, isFalse);
    expect(camera.takeInitialFit(navigating: true), isFalse);
  });

  test('navigation zoom is set once and recenter preserves the user zoom', () {
    final camera = NavigationMapCamera();
    camera.follow(navigationStarted: true);
    expect(camera.forPosition(fix())!.toJson(), [
      'newLatLngZoom',
      [19.0, 73.0],
      16.0,
    ]);
    expect(
      camera.forPosition(fix(position: const LatLng(19.001, 73)))!.toJson(),
      [
        'newLatLng',
        [19.001, 73.0],
      ],
    );
    camera.browse();
    camera.follow();
    expect(camera.forPosition(fix())!.toJson(), [
      'newLatLng',
      [19.0, 73.0],
    ]);
    expect(camera.following, isTrue);
  });

  test(
    'route redraws cannot refit a map after the initial overview or a user touch',
    () {
      final camera = NavigationMapCamera();
      expect(camera.takeInitialFit(navigating: false), isTrue);
      expect(camera.takeInitialFit(navigating: false), isFalse);
      camera.browse();
      expect(camera.takeInitialFit(navigating: true), isFalse);
      expect(camera.takeInitialFit(navigating: false), isFalse);
      final touchedBeforeStyleLoad = NavigationMapCamera()..browse();
      expect(touchedBeforeStyleLoad.takeInitialFit(navigating: false), isFalse);
    },
  );

  test('unreliable GPS and paused navigation never pull the camera', () {
    final camera = NavigationMapCamera();
    expect(camera.forPosition(fix(held: true)), isNull);
    expect(
      camera.forPosition(
        const NavigationState(
          phase: NavigationPhase.paused,
          position: LatLng(19, 73),
        ),
      ),
      isNull,
    );
    expect(
      camera.forPosition(
        const NavigationState(phase: NavigationPhase.navigating),
      ),
      isNull,
    );
    expect(camera.forPosition(fix())!.toJson().first, 'newLatLngZoom');
  });

  testWidgets(
    'vertical map dragging reaches the native surface instead of scrolling the page',
    (tester) async {
      final map = TestMapSurfaceController();
      final camera = NavigationMapCamera();
      final page = ScrollController();
      addTearDown(page.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: page,
              child: Column(
                children: [
                  SizedBox(
                    height: 220,
                    child: NavigationMapTouchRegion(
                      onBrowse: camera.browse,
                      child: PlatformViewSurface(
                        controller: map,
                        hitTestBehavior: PlatformViewHitTestBehavior.opaque,
                        gestureRecognizers: navigationMapGestures(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 1200),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.dragFrom(const Offset(100, 140), const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(map.events.whereType<PointerMoveEvent>(), isNotEmpty);
      expect(page.offset, 0);
      expect(camera.following, isFalse);
      await tester.dragFrom(const Offset(100, 400), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(page.offset, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('two-finger map gestures are forwarded without page scrolling', (
    tester,
  ) async {
    final map = TestMapSurfaceController();
    final camera = NavigationMapCamera();
    final page = ScrollController();
    addTearDown(page.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: page,
            child: Column(
              children: [
                SizedBox(
                  height: 220,
                  child: NavigationMapTouchRegion(
                    onBrowse: camera.browse,
                    child: PlatformViewSurface(
                      controller: map,
                      hitTestBehavior: PlatformViewHitTestBehavior.opaque,
                      gestureRecognizers: navigationMapGestures(),
                    ),
                  ),
                ),
                const SizedBox(height: 1200),
              ],
            ),
          ),
        ),
      ),
    );
    final first = await tester.startGesture(const Offset(100, 100), pointer: 1);
    final second = await tester.startGesture(
      const Offset(160, 100),
      pointer: 2,
    );
    await first.moveTo(const Offset(70, 120));
    await second.moveTo(const Offset(190, 80));
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(
      map.events.whereType<PointerMoveEvent>().map((e) => e.pointer).toSet(),
      hasLength(2),
    );
    expect(page.offset, 0);
    expect(camera.following, isFalse);
    expect(tester.takeException(), isNull);
  });
}
