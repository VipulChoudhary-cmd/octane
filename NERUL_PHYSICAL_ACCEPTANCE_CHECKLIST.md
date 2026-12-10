# Nerul Android physical acceptance — Phases 5.5, 6, 7, 8 and 9

**All checklist items below are pending / NOT RUN in Phase 9.** Building the APK, mock widgets, live read-only APIs, OSM presence and PostGIS tests do not complete these observations. Earlier user-reported login/profile/session/map behavior remains historical evidence only.

Record device/model/Android version, APK build date, network arrangement, observed PASS/FAIL/BLOCKED, time and brief evidence beside each item. Use accurate data at real stations. Do not fabricate stations, availability reports or photos to populate a state. An empty history/gallery is a valid acceptance state. Do not change station verification automatically from this checklist.

## Environment preparation

- [ ] Docker backend and database are running (`docker compose ps`); `/health` reports healthy, database/PostGIS ready.
- [ ] Phone can open `http://<current-laptop-LAN-IP>:8000/health` on the field network. Keep laptop/Docker awake and on that network; arrange Wi-Fi/hotspot reachability before travel.
- [ ] Phone has internet for Supabase, OpenFreeMap style/tiles and other existing map services.
- [ ] Install the latest `mobile/build/app/outputs/flutter-apk/app-debug.apk` without clearing app data. Phase 9 built artifact is 227,633,781 bytes; no installation was performed by the agent.
- [ ] Confirm the APK's `API_BASE_URL` targets the reachable laptop, ending `/api/v1`. If IP changed, update ignored `.local/mobile-defines.json`, rebuild and reinstall before departure.
- [ ] Confirm actual dataset: 8 local stations, including 4 OSM stations, with 3 imported empty-offering records and 1 imported CNG offering. Four seeds remain development examples, not verified field landmarks.
- [ ] Phone/laptop have adequate battery, mobile data and storage; suitable GPS/foreground permissions can be granted.

Useful preparation commands from `D:\octane`:

```powershell
docker compose up -d
docker compose exec -T backend python -m tests.phase9_live_smoke
```

From `mobile`, if a rebuild is needed: `flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json`. Use the established Android/ADB installation process from the Phase 5.5 testing report; select the actual device, retain its app data and do not print credentials.

## Station data and map observations

- [ ] Guest Map displays imported markers with reasonably visible database attribution and existing provider attribution.
- [ ] Select an actual imported station and compare its center with physical entrance/dispensing location safely. Record differences; a representative OSM center may be offset.
- [ ] Compare supplied names/brands and missing addresses against reality without inventing replacements. Inspect [actual imported coordinates](OSM_NERUL_IMPORT_REPORT.md).
- [ ] Every new OSM station is labeled unverified, with OpenStreetMap source. Historical seed VERIFIED labels must not be interpreted as field confirmation.
- [ ] Nearby has sensible straight-line nearest-first distances, location/radius selection and expected results outside the pilot.
- [ ] Search partial names, brand and available locality; clear and recover from no matches. Rapid typing settles on the latest query.
- [ ] Fuel filters include only established offerings. Imported CNG matches CNG; the other three imports do not match specific fuels merely because their names mention petrol.
- [ ] Empty offerings explain that fuel information has not been established and reporting is disabled. Known CNG without eligible reports shows UNKNOWN with no claimed report time/freshness.
- [ ] Trust filters separate imported unverified records; state/freshness/fuel filters retain their existing same-fuel behavior. No synthetic reports are needed to demonstrate a missing state.
- [ ] Nearby → details → View on map selects/highlights the same UUID and centers the map; back/tab navigation retains useful search/filter state.
- [ ] Details displays all offered fuels, history and evidence empty/loading states. Report geographic verification is separate from station trust/freshness.
- [ ] Attribution dialog displays OSM/ODbL/source URLs; native map attribution is visible. Background/resume, pan/zoom and style recreation work.

## Contributions at an actual eligible station

- [ ] Acquire real GPS at the actual listed station. Record accuracy; it must satisfy the unchanged **≤35 m** limit. Do not spoof GPS or loosen thresholds.
- [ ] Inspect the established offered fuels. Submit one accurate observed fuel availability report only if the station and offered product are correct and the existing distance rule passes.
- [ ] Report appears in public station history and the current account's history; current availability and request freshness update on details/Nearby/Map.
- [ ] Effective distance remains `max(0, raw distance − GPS accuracy)`; report VERIFIED ≤50 m / POSSIBLE ≤150 m behavior is explained correctly. Poor GPS/distant contributions reject without fabricated accepted reports.
- [ ] The existing five-minute duplicate protection rejects an actual same-user duplicate attempt; it does not create a second report.
- [ ] Where permitted, capture/select an appropriate real public photo. Preview/replace/cancel works; accurate report is saved before photo upload.
- [ ] Successful photo appears in preview/gallery, with correct report/upload dates and complete fuel context; full-screen back/pinch zoom works.
- [ ] Interrupt photo upload and retry after recovery. Retry sends only the photo, preserves ownership and does not add another report. Current in-memory retry does not promise survival after process death.
- [ ] Personal report/evidence statistics and histories update after accepted contributions; imported stations never count as one's contributed stations.
- [ ] Add a genuinely unmapped station **only if encountered** inside scope, with accurate identity/address and established fuels. Otherwise mark this case NOT APPLICABLE, not fabricated PASS.
- [ ] Real Add uses precise GPS, tap selection/recenter, duplicate candidate review and legitimate distinct-station confirmation. The new community station remains unverified, has UNKNOWN initial stock and appears in discovery/own history.
- [ ] Incomplete OSM fuel offerings are recorded for later moderation; ordinary users cannot silently establish unsupported products or edit/import bulk station data.

## Authentication, privacy and reliability

- [ ] Guest browse Map/Nearby/details/public history/evidence without login. Contribution/private-history actions prompt login.
- [ ] Log in and log out using real authorized accounts; protected Profile loads and editing works, guest browsing remains available after logout.
- [ ] Close/reopen the installed app: session restores. Separately observe a real token expiry and successful refresh/protected request; restart persistence alone is insufficient evidence.
- [ ] Complete installed-app email confirmation callback if still pending; record delivery/callback problems truthfully.
- [ ] Own statistics and all private histories match the active account. Zero contributions show zero/empty results.
- [ ] Switch accounts, including during a delayed/offline request or open personal photo viewer. Previous identity/history/private data and pending retry clear; old responses cannot overwrite the new account.
- [ ] Location permission denial/permanent denial/services off/timeouts have useful recovery; grant precise permission/re-enable services/settings and retry successfully.
- [ ] Camera/gallery denial/cancel/invalid image/oversized image has appropriate guidance; no crash.
- [ ] API/internet interruption and restoration recover Details/history/gallery/Profile/search; retained pages, retry and pagination work without automatic contribution replay.
- [ ] Logout during a report/photo flow closes or protects original-account work; another account cannot upload/retry a photo against someone else's report.

## Acceptance record and next checkpoint

| Device / Android | APK / date | Check | Observed result | Evidence / follow-up |
|---|---|---|---|---|
| Pending | Pending | Pending | NOT RUN | User field exercise required |

Record physical coordinate/name discrepancies for a reviewed correction. If a seed is confirmed development-only, prepare a cleanup proposal and obtain explicit user approval before removal/replacement/archival. Do not silently merge it with a nearby OSM listing or promote station trust. No checklist result automatically changes the database.

Phase 10 engineering prerequisites exist, but Phase 10 has not begun. This consolidated device/field exercise is the next checkpoint. See [Phase 9 implementation](PHASE_9_IMPLEMENTATION.md) for automatic evidence and limitations.
