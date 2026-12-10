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

The stale counter test has been replaced with an Octane guest/profile navigation test. Full analysis passes and all 16 current Flutter tests pass; widget/plugin doubles do not verify real Supabase sessions or physical GPS. Foreground fine/coarse location permissions are declared in the main manifest; debug builds retain local HTTP access. Toolchain: Flutter 3.47.5 / Dart 3.13.4; the lockfile requires Flutter >=3.44 / Dart >=3.12.
