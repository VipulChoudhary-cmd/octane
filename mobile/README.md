# Octane Android client

Flutter + Riverpod + GoRouter + Dio + MapLibre/OpenStreetMap. Student demonstration focused on Nerul, Navi Mumbai. Supabase provides Auth only; business data comes from the existing FastAPI/PostGIS backend.

From this directory:

```bash
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_CLIENT_KEY=YOUR_PUBLISHABLE_OR_ANON_KEY --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Use the computer's reachable LAN address for a physical Android phone. The existing debug manifest permits HTTP; use HTTPS for a release backend. Never pass JWT secrets or service-role keys to Flutter. Without Auth defines the app can browse as a guest.

Enable email/password signups and allow `io.octane.app://auth-callback/` in Supabase Redirect URLs. The SDK owns session persistence and automatic refresh. Reporting requires login; only the report owner can upload evidence. Pending photos are in memory, account-scoped and cleared on logout.

See [the Phase 5.5 report](../PHASE_5_5_TESTING_REPORT.md) for current setup, full results, physical-phone commands and the manual checklist. Full checks:

```bash
flutter analyze
flutter test
```

The Add tab now supports authenticated station contribution with backend fuel catalog, current foreground GPS/accuracy, MapLibre tap selection/recenter, duplicate review and distinct-station confirmation. Guests see a login/register prompt. New stations are explicitly unverified; offered fuels start UNKNOWN. A successful create refreshes the map. Uncertain writes are never automatically retried; inspect the map before a deliberate retry.

Phase 6 verification: full analysis has no issues, all **34 Flutter tests pass**, and the debug Android APK builds. Native GPS/map behavior still needs the phone checklist in [PHASE_6_IMPLEMENTATION.md](../PHASE_6_IMPLEMENTATION.md). The Phase 5.5 historical baseline was 16 tests; its remaining field acceptance is still pending. Widget/plugin doubles do not verify real Supabase sessions or physical GPS. Foreground fine/coarse location permissions are declared in the main manifest; debug builds retain local HTTP access. Toolchain: Flutter 3.47.5 / Dart 3.13.4; the lockfile requires Flutter >=3.44 / Dart >=3.12.

The existing ignored public define file can build the current debug artifact from this directory:

```powershell
flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json
```

The resulting `build/app/outputs/flutter-apk/app-debug.apk` has not been installed or field-tested in Phase 6. Backend migration `20261210_02` is already applied locally; other existing databases must back up and run Alembic before using the new APIs. Optional station policy settings live on the backend and are returned with the catalog; no new Flutter defines are required.
