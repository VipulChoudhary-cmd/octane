# Octane Phase 13A · Mobile UI and design system

15 December 2026 · Flutter implementation complete · Android device acceptance pending

## User experience

Map remains the initial route. The Octane header separates refresh from MapLibre's compass, attribution and native location indicator. The four destinations use Material 3 navigation. The map still uses its own default query. Nearby owns the existing search, horizontally scrolling fuel filters, availability, verification and radius controls.

Filled and outlined pump icons distinguish verified and unverified stations. Selecting a pump enlarges it. A single offered fuel can supply a check, cross, warning or question badge. Multiple products or missing offerings leave the pump without a stock badge because the API supplies no station-wide fuel state. Sprites are generated locally, reused by style and added in a batch of symbols. Marker retry redraws existing data. The original camera inputs are tracked separately so a status-only change does not recenter the map. Native location rendering and the existing basemap remain provider-controlled.

The Nearby cards, scrollable preview and dedicated details separate identity, straight-line distance, trust, offered fuels and report age. The preview can be dragged down or closed explicitly. The reporting sheet stacks choices at narrow widths, marks the selected choice, wraps photo actions and groups GPS feedback and refresh. It retains Available and Not available as the only submissions. Photos remain optional in this implementation. Upload recovery, account checks, duplicate-tap guards and GPS checks are preserved.

Startup, authentication, registration, Add Station, profile, contribution histories, photographs, pending uploads and administrator screens share the new themes. Dialogs, input errors, progress, selected chips and snackbars use Material feedback. There is no new animation loop, API request, map style, dependency or navigation destination.

## Design reference

[Public Sans v2.001 from USWDS](https://github.com/uswds/public-sans/releases/tag/v2.001) is bundled as static TTFs with OFL 1.1 and the upstream license notes. Regular, Medium, SemiBold, Bold and ExtraBold map to 400, 500, 600, 700 and 800. Noto Sans, Roboto and system fallback cover unsupported characters where installed. This checkout has no Hindi or Marathi localization. No additional script font was bundled. Text scaling remains enabled.

| Role | Size in sp | Weight |
|---|---:|---:|
| Wordmark | 32 | 800 |
| Screen title | 24 | 700 |
| Section | 18 | 600 |
| Station and distance | 16 | 600 |
| Body and button | 14 | 400 and 600 |
| Filter and status | 13 | 500 and 600 |
| Secondary | 12 | 400 |

| Token | Light | Dark |
|---|---|---|
| Primary | #163F34 | #62C99B |
| Background | #F5F7F6 | #101614 |
| Surface | #FFFFFF | #1A2420 |
| Container | #F5F7F6 | #24302A |
| Text | #17211D | #EDF3EF |
| Secondary text | #596861 | #A0ADA6 |
| Border | #E1E7E3 | #34423A |

Signal tints use #168653 for available, #D34545 for unavailable, #D49A29 for limited or older information and #8B949E for unknown. Foreground variants provide contrast. Icons and words carry the meaning. The UI consumes the existing server freshness and display formatter. Spacing uses 4, 8, 12, 16, 20, 24, 32 and 40 dp. Fields and cards use 12 and 16 dp radii, sheets use 24 dp upper corners and button targets start at 48 dp. Elevation defaults to zero with 2 dp for raised controls.

## Widget previews

These 390 × 844 Flutter renders use test fixtures, including simulated GPS and station data. They were inspected in both themes. The report sheet appears over a test launcher. No pre-change screenshots or device captures were available.

The six Nearby, station preview and reporting renders remain local.

## Validation

Commands ran from `mobile/`. Baseline analysis was clean. Overlapping initial invocations encountered a shader write error. An isolated baseline recorded 132 passes and nine failures from the Vulkan-only ink sparkle asset under SkSL. The affected authentication case passed with Impeller. After regenerating test assets and running the redesign checks, the default renderer passed the entire suite. No test was skipped or disabled to handle the shader issue.

| Check | Result |
|---|---|
| `flutter pub get` | Passed, no dependency or lockfile change |
| `dart format` on changed Dart files | Passed |
| `flutter analyze --no-pub` | No issues |
| `flutter test --no-pub -r expanded` | 147 passed, 0 failed, 0 skipped |
| `flutter build apk --debug --no-pub` | Built `build/app/outputs/flutter-apk/app-debug.apk` with default debug configuration. Gradle emitted Java compatibility warnings. Font assets and licenses were present in the APK. |
| ADB device enumeration | No attached device |

Six new tests cover local font loading, weight selection, signal contrast, both themes, large status labels, marker PNG generation and report selection at 320 × 568 with 200% text. Intermediate tests caught a Nearby card outside the test viewport and an unbounded vertical selection control. Both were corrected. Existing tests cover route handoffs, discovery filters, authentication, report payloads, location validation, duplicate dispatch, photo retry and account isolation. No live backend, field or physical acceptance credit is implied.

## Files

Paths below are relative to `mobile/` unless indicated.

- Added `assets/fonts/PublicSans-{Regular,Medium,SemiBold,Bold,ExtraBold}.ttf`, `OFL.txt` and `LICENSE.md` in the same directory. Updated `pubspec.yaml`.
- Updated `lib/{main,app,startup}.dart`, `lib/routing/app_router.dart` and `lib/core/theme/{app_colors,app_theme}.dart`. Added `lib/core/theme/components.dart` for OctaneBrand, Notice, BusyLine and SheetGrip.
- Under `lib/features/map/`, updated `map_screen.dart` and added `station_marker.dart`. Under `lib/features/stations/`, added `fuel_status.dart` and updated `nearby_screen.dart`, `station_details_screen.dart`, `station_verification_label.dart`, `station_location_picker.dart`, `report_availability_sheet.dart`, `add_station_screen.dart`, `evidence_gallery.dart` and `osm_attribution.dart`.
- Under `lib/features/`, updated `auth/auth_screen.dart`, `admin/admin_screen.dart` and `profile/{profile_screen,contribution_history_screen,pending_uploads_screen}.dart`.
- Added `test/design_system_test.dart` and extended `test/report_availability_sheet_test.dart`. Repository documentation includes `PROJECT_CONTEXT.md`, this report and six PNGs in `docs/phase-13a/`.

## Remaining acceptance

1. Launch a configured Android build. Check native map tiles, marker size at different densities, tap selection, camera handoff, location dot, attribution, rotation and resume. Check permission denial, recovery and refresh.
2. Exercise search and filters, scroll long names and histories, verify TalkBack focus, keyboard insets, system navigation, landscape and large fonts on small phones. Test contrast against real basemap tiles.
3. With authorized test accounts, verify sign-in, registration, GPS, camera and gallery, upload failure and retry, pending items after restart, logout isolation and role-gated review. No live submissions were made.

FastAPI, PostgreSQL/PostGIS, deployment, authentication logic, API requests, Riverpod controllers, verification thresholds, prevention of duplicate reports and availability calculations are unchanged. Future work could evaluate a compatible dark basemap, localized typography and richer station information if authoritative data becomes available. No new search, navigation service, clustering, offline workflow, prices, hours or reporting capabilities were introduced. No subsequent phase was started.
