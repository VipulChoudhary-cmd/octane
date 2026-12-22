# Interactive navigation map — Android v0.3.9+21

Users can drag, pinch-zoom, rotate and tilt the map while navigation is running.
Touching the map switches the camera into browsing mode. GPS tracking, voice
instructions, progress, upcoming fuel/EV points and rerouting continue. The
**Recenter** button returns to following the current location without changing
the user's zoom, bearing or tilt. Starting or resuming navigation sets the
navigation zoom once; subsequent GPS updates only move the center.

Two causes made the previous map feel fixed: every GPS update set the camera
back to the current position at zoom 16, and the parent page could win vertical
drags over the embedded native map. The native map now receives eager gesture
recognizers, while a raw pointer listener observes user input without taking
the gesture away from MapLibre. Touches on the surrounding page still scroll
the page normally. The map explicitly enables pan, zoom, rotation and tilt.

Camera control is separate from navigation state. Browsing does not pause GPS
or guidance. Route/marker redraws and reroutes do not fit or reset the camera
after the initial preview. **Fit route** requests an overview in browsing mode
without clearing/rebuilding annotations or changing the trip. A touch before
the initial style load prevents a late camera fit from overriding that input.
Unreliable GPS and paused navigation do not move the camera. Both camera modes
retain the current-location marker and upcoming-station updates.

This is a client-only update. The backend, station data, API, free services,
database revision and permissions are unchanged. Signing uses the existing
release certificate and this APK updates newly signed v0.3.0–v0.3.8 directly.

## Verification

Six focused regression tests passed. They exercise GPS updates after browsing,
initial zoom versus later position updates, recentering, prevention of repeated
route fits, unreliable/paused GPS, and vertical/two-finger event forwarding
through a native-platform-view surface inside a scrolling page. The gesture
tests also confirm that drags outside the map can still scroll the page.

**214 Flutter tests passed.** Signed-APK checks are recorded below after the build.
Static analysis has no errors or warnings; informational notices remain. Actual
handset map gestures and driving acceptance still need physical-device testing.
