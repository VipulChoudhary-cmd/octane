# Foreground driving navigation — Android v0.3.4+16

Open a station, select **Get directions**, then **Start navigation**. Octane
gets a fresh precise location and route, shows the next maneuver and its
distance, tracks remaining road distance/duration and estimated arrival time,
and automatically recalculates after a sustained departure from the route.
The map shows a green current-position marker with follow/fit controls.
Mute, repeat instruction, pause, resume and stop controls are available.

Navigation works while this screen is open and Octane is in the foreground.
Leaving the foreground pauses GPS, speech and pending requests; resuming is
explicit and acquires a new fix/route. Closing the screen disposes navigation.
Active navigation keeps the display awake. Pause, stop, arrival, app background
and disposal release that flag. Navigation adds no background location permission,
foreground service, microphone permission or paid speech/navigation SDK. The
existing camera dependency contributes `RECORD_AUDIO` in both the old and new
APK; navigation never requests or uses microphone access. APK permissions are
unchanged from v0.3.3.

## Route instructions and progress

The existing public station directions POST now returns `steps` in addition
to its existing fields. OSRM is requested with `steps=true`. The backend uses
the steps' full, unsimplified GeoJSON geometries to build a single polyline,
and assigns each maneuver an index into exactly that polyline. It validates
finite coordinates, step mode/measurements, endpoint continuity, maneuver
locations, sorted topology, depart/arrival, and total step distance. Consecutive
duplicate vertices, including OSRM's repeated arrival endpoint, are collapsed.
Limits remain 2 MiB, 20,000 points, with at most 2,000 maneuvers. Existing clients
can ignore the additional `steps` field; routes without steps remain previews.

English instructions are generated deterministically from mapped OSRM maneuver
types, modifiers, roundabout exits and bounded/cleaned road names. No AI invents
directions. The driving profile is for cars, not motorcycle-specific routing.

GPS progress is calculated locally by projecting fixes onto a bounded part of
the route. Forward search is limited by elapsed time to reduce jumps at loops
and crossing roads. Distance estimates follow polyline progress; remaining time
uses the remaining fraction of each step's modelled duration. There is no live
traffic or observed-speed-based arrival prediction. This is local route tracking,
not a full navigation SDK with global road-network map matching or lane guidance.

## GPS, rerouting and failure handling

Navigation requires a fix no older than 10 seconds and reported accuracy of
35 m or better. A usable route must start within 75 m of the GPS fix. Stale,
out-of-order, implausibly jumping or inaccurate fixes do not trigger rerouting.
Missing fresh updates for 15 seconds holds turn guidance. A fresh valid fix can
restore it. Location permission/service/stream failures pause navigation.

Off-route detection requires distance greater than `max(40 m, 2 × GPS accuracy)`,
at least three accepted fixes and at least six seconds of sustained departure.
Turn speech is held while off-route. Automatic reroutes have at least 30 seconds
between requests, coalesce in flight, honour backend `Retry-After`, and use only
the latest accepted fix. Failures keep the previous route and label its estimates;
they do not keep speaking obsolete turns. Arrival requires two accepted fixes
near the mapped road endpoint, and tells the user to check the station entrance.

The existing shared PostgreSQL rate gate still spaces upstream calls by over
one second across workers/deploy overlap. The bounded short-lived memory cache,
provider backoff and identifying User-Agent remain. GPS progress does not call
the backend or map-matching service on every fix. No new database schema or rows
are needed; trip origins are not written to disk, database or application logs.

## Voice and free service constraints

Android's native TextToSpeech API is bridged through a small platform channel.
Only an installed offline English voice is selected, preferring an Indian
English voice when available. Spoken instruction prompts are deduplicated by
maneuver/distance band. Missing voices or initialization failure leave visual
navigation usable. No voice audio is uploaded, no API key is needed, and system
volume/mute settings are preserved. Android stops speech again in `onPause`.

The same free FOSSGIS/OSRM routing service remains suitable only for reasonable
non-commercial usage; its shared one-request-per-second limit and lack of uptime
guarantee still apply. Automatic rerouting cannot guarantee availability when the
public service is busy or the connection is lost. There is no live traffic,
offline route calculation, screen-off guidance or background navigation.

References:

- [OSRM route steps and maneuvers](https://project-osrm.org/docs/v5.24.0/api/)
- [FOSSGIS service policy](https://routing.openstreetmap.de/about.html)
- [OSRM public-server restrictions](https://github.com/Project-OSRM/osrm-backend/wiki/Demo-server)
- [Android TextToSpeech](https://developer.android.com/reference/android/speech/tts/TextToSpeech)
- [Android offline voice property](https://developer.android.com/reference/android/speech/tts/Voice#isNetworkConnectionRequired())

## Validation

The complete suites passed: **180 Flutter tests and 417 backend tests**. Flutter
analysis reported no errors or warnings (46 informational notices remain).
Coverage includes route geometry and instructions, local progress, GPS accuracy,
stale/jumping fixes, no-request GPS updates, reroute debounce/backoff, failed and
cancelled reroutes, foreground pause/resume, mute/repeat, missing voices, arrival,
GPS signal loss and the in-app start/stop UI. Speech calls use a fake Android
channel in tests; GPS uses a simulated stream. Physical driving/navigation and
audible speech have not been tested on an Android device.

A real public-coordinate Navi Mumbai provider response was checked and saved
locally for repeat parsing without extra routing calls: 5,400.6 m, 503.8 s,
113 deduplicated vertices and nine maneuvers, including named roads and a fork.

The APK uses the existing production configuration, package `com.example.octane`
and existing release key, version **0.3.4+16**. It updates newly signed
v0.3.0–v0.3.3 APKs. The original Phase15 certificate remains different.

## Production rollout and artifact

Feature commit `6cd467a59ddffcfc19e085e8f88c467524717ecf` was published to
`VipulChoudhary-cmd/octane` and the existing `synkline/octane` Render source.
Render Free deploy `dep-dcklstcipgvc73ca9q30` became live on 21 December 2026;
automatic deployment remains disabled. The readiness check passed and recent
deployment error logs were empty. No schema migration or station data changes
were made.

A live route request using public test coordinates returned 2,145.6 m, 199.8 s,
44 vertices and five maneuvers. Indices, departure/arrival and instructions
validated, and the identical cached repeat matched. The statewide overview
still returned 1,474 active locations, with nine groups summing to that total.

Signed artifact: `Octane-Maharashtra-0.3.4-16.apk`, 95,351,374 bytes.
SHA-256: `e4b8180b7c74915bbb1d79c74a3ac70a5a0b01735c91738019e1d18cb3e0a79e`.
Signature Scheme v2, matching release certificate, package/version,
non-debuggable status and 16 KB ZIP alignment verified. The artifact contains
the new navigation UI and native Android TextToSpeech bridge. Its permissions
exactly match v0.3.3. Signing keys/passwords remain outside Git and release assets.
No Android device was connected for installation or audible guidance testing.
