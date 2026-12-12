# Phase 12 consolidated acceptance · NOT STARTED

The original 95 cases are retained below for traceability. Run the 43 No rows against isolated test infrastructure for regression when appropriate. Earlier local passes are recorded in PHASE_10_5A_ACCEPTANCE_REPORT.md. Perform the 39 Yes rows as 10.5B using the signed HTTPS build, and group the 13 Field rows into one Nerul visit for 10.5C where safe. Reuse genuine observations across related E and N cases. Never simulate GPS, fabricate a station, or submit artificial live availability. Log conditional omissions with reasons. No destructive or external operation without its own approval.

Use actual deployed /api/v1 over HTTPS in place of development network instructions. For A05 and E02 use immediate registration or login, retaining a separate callback check only where applicable. Capture device, build, host, time, expected and actual result, redacted evidence, defect severity and retest outcome. Execute sensitive synthetic actions only on isolated fixtures. Review stop conditions after every critical failure. Sections below are planning records only.

## Original acceptance and regression

| ID | Preconditions | Steps | Expected | Actual | State | Severity | Device |
|---|---|---|---|---|---|---|---|
| B01 | Migrated isolated test DB | Run complete pytest suite with TEST_DATABASE_URL; save output | All tests pass; record passed/failed/skipped/deselected totals | — | NOT RUN | High | No |
| B02 | Same isolated DB | Select `-m postgis` | Real spatial, transaction and constraint cases pass; subset not double-counted | — | NOT RUN | High | No |
| B03 | OpenAPI and running API | Compare public/protected/admin routes, bodies, status codes and pagination with implementation report | Contracts match; malformed IDs/limits rejected; no SQL or secrets in errors | — | NOT RUN | High | No |
| B04 | DB available; separate unavailable target | Call root/API health; test absent DB only on isolated server | Ready with PostGIS; bounded 503 when unavailable; no false readiness | — | NOT RUN | High | No |
| B05 | No identity, invalid/expired/wrong issuer/audience/algorithm tokens | Request protected writes and private/admin reads | 401 challenge; no write; no bypass via API keys or anonymous Auth | — | NOT RUN | Critical | No |
| B06 | Two isolated users | Read each private profile/stats/history; spoof user IDs; upload against other report | Identity from verified subject; cross-account writes/reads rejected | — | NOT RUN | Critical | No |
| B07 | Profile absent for isolated verified subject | Concurrent first requests from separate sessions, then edit display name | One profile; local edits retained; metadata cannot assign ADMIN | — | NOT RUN | High | No |
| B08 | Existing profile with conflicting email | Resolve another subject using same email | 409; no ownership reassignment or account linking by email | — | NOT RUN | Critical | No |
| B09 | Valid user and station | Probe GPS accuracy 35/above 35 and effective-distance boundaries 50/150 | Existing exact boundary semantics preserved; too far/poor GPS rejected | — | NOT RUN | High | No |
| B10 | Isolated station | Probe Nerul boundary, station GPS/distance, strong/possible duplicates and confirmation IDs | Existing thresholds/name/operator matching and distinct review preserved | — | NOT RUN | High | No |
| B11 | Catalog and offered fuels | Add inactive/invalid IDs, unoffered/disabled fuel reports; browse dynamic catalog | Correct validation; no hardcoded catalog or inferred fuel/stock | — | NOT RUN | High | No |
| B12 | Report timestamps around thresholds | Check FRESH 30 min, RECENT 2 h, AGING 6 h, STALE, future/missing times | Configurable authoritative freshness policy matches all public surfaces | — | NOT RUN | High | No |
| B13 | Isolated station data | Search escaped strings, multi-fuel ANY, same-fuel availability, trust/radius and limits | Filters precede pagination; stable nearest-first results; no SQL injection | — | NOT RUN | High | No |
| B14 | Multi-fuel reports/photos | Page history/gallery at limits and offsets, refresh after inserts | Stable timestamp/UUID order, complete fuel items, no duplicate image entries | — | NOT RUN | Medium | No |
| R01 | Isolated user/station | Submit report with UUID key; discard successful response; retry exact payload | Same report ID/result; exactly one report/item/receipt | — | NOT RUN | High | No |
| R02 | Successful report receipt | Retry same key with changed state/GPS/fuel; use key as another user and another operation | Changed payload conflicts; account and operation scope independent | — | NOT RUN | Critical | No |
| R03 | Independent DB connections | Concurrent equivalent report requests with same key, distinct keys and omitted keys | Same-key requests replay; matching new intentions respect five-minute conflict | — | NOT RUN | High | No |
| R04 | Isolated station/user | Change status, fuel, user and duplicate-window age; retain spatial cases | Legitimate nonduplicates accepted; exact existing duplicate semantics retained | — | NOT RUN | High | No |
| R05 | Isolated community creation | Lose response and replay same station key; reorder fuel/confirmation lists; change address | Equivalent replay returns original; material changes conflict | — | NOT RUN | High | No |
| R06 | Independent sessions | Concurrent station requests with same/different keys and distinct nearby stations | At most one same intention; geographic duplicate review serialized; distinct confirmed stations allowed | — | NOT RUN | High | No |
| R07 | Isolated importer snapshot | Compete community create and OSM apply at same point | Compatible lock order; one station or explicit conflict; no silent merge | — | NOT RUN | High | No |
| R08 | Fault-injection test DB | Fail report-item/receipt and station-fuel/receipt insertion after flush | Whole contribution rolls back; no successful receipt or partial relationship | — | NOT RUN | Critical | No |
| R09 | Two independent connections | Hold advisory lock, start competitor, roll back/commit holder | Competitor waits then proceeds; no leaked locks or deadlock | — | NOT RUN | High | No |
| R10 | Isolated DB | Violate receipt identity, station/fuel and OSM identities, state checks and FKs | Constraints reject invalid data; valid history retained | — | NOT RUN | Critical | No |
| R11 | Backup and populated clone | Compare pre/post migration original-column fingerprints and FKs; fresh bootstrap plus upgrade | Old UUIDs/ownership/provenance/items/photos unchanged; neutral new defaults; head revision | — | NOT RUN | Critical | No |
| R12 | Saved real/synthetic OSM input | Dry run, safe isolated apply, repeat; compare fields and source revisions | Dry run read-only; repeat no writes; disabled fuels/trust/community ownership preserved | — | NOT RUN | High | No |
| R13 | Isolated server | Restart backend during/after a keyed write; retry after recovery | Durable result recovered or rolled back cleanly; no duplicate | — | NOT RUN | High | No |
| R14 | Isolated server with controllable unavailable DB | Interrupt DB/service, restore, retry same intention | Safe bounded failure; meaningful response; no SQL disclosure; correct recovery | — | NOT RUN | High | No |
| M01 | Ordinary user and isolated selected account | List/show roles; grant/revoke using CLI; try unknown/unselected target | Explicit existing account required; role changes audited; profiles/contributions preserved | — | NOT RUN | Critical | No |
| M02 | Guest, ordinary user, ADMIN | Exercise every administrative read/write/image route with each identity | 401/403/authorized result; client role/profile metadata cannot escalate | — | NOT RUN | Critical | No |
| M03 | Active admin token | Revoke server role; reuse token and cached Flutter profile | Backend denies next action; UI refresh removes controls and handles 403 | — | NOT RUN | Critical | Yes |
| M04 | Unverified station with provenance and owner | Verify then revoke with meaningful reason; inspect public filters/details | UUID/source/owner/history retained; flag/status agree; audit records actor/time/reason | — | NOT RUN | High | No |
| M05 | Existing station, active catalog product | Add offering twice, disable and reactivate it | One relationship; initial UNKNOWN; no synthetic report; history remains | — | NOT RUN | High | No |
| M06 | Offering with historical report | Disable offering while competing report starts; inspect discovery/details/history | New report serialized/rejected after disable; active discovery excludes offering; history retained | — | NOT RUN | High | No |
| M07 | User, missing fuel, existing station | Submit, repeat, attempt guest/invalid/already-active fuel suggestion | Private pending identity; one pending pair; proper validation/authentication | — | NOT RUN | High | No |
| M08 | Pending suggestion | Approve/reject; race competing decisions and fail audit insert | One terminal decision; approval association and audit atomic; rejection changes no offering | — | NOT RUN | High | No |
| M09 | At least two eligible reports | Hide latest, then remaining, then restore | Older eligible report/freshness selected; UNKNOWN without eligible history; restore participates | — | NOT RUN | High | No |
| M10 | VERIFIED/POSSIBLE/MISMATCH history | Moderate reports and inspect location status, timestamps and ownership | Moderation separate from geography; no rewritten GPS classification or original timestamps | — | NOT RUN | High | No |
| M11 | Evidence linked to eligible report | Hide/restore image; inspect all lists, report references, counts and original URL | Hidden public bytes 404 and references/counts excluded; restored content eligible again | — | NOT RUN | Critical | No |
| M12 | Visible evidence, parent report | Hide parent; try upload, public byte URL and admin review image | Parent visibility authoritative; upload rejected; admin-only review still possible | — | NOT RUN | Critical | No |
| M13 | Original contributor and another account | View hidden own contribution/history and totals; attempt other account reads | Owner retains labels/safe reason; no hidden public URL; totals still submitted contributions | — | NOT RUN | Critical | No |
| M14 | Admin actions and audit fault injection | Inspect audit paging; attempt ordinary access; fail audit write | Private immutable-through-API history; state and audit roll back together | — | NOT RUN | Critical | No |
| M15 | Admin list beyond one page | Page/retry stations, suggestions, reports, photos and audit; open associated photo | Bounded stable pages; empty/loading/error states; authorized image fetch | — | NOT RUN | Medium | Yes |
| F01 | Existing locked dependencies | Resolve dependencies; analyze; complete widget/unit tests; build debug APK | Zero analysis issues; all tests pass; build succeeds; counts/logs retained | — | NOT RUN | High | No |
| F02 | Guest app | Navigate Map, Nearby, Details, gallery, Profile and Add/login prompts | Public browsing works without account; correct protected-action prompts | — | NOT RUN | High | Yes |
| F03 | Station data | Search/filter/clear/radius; scroll, refresh, navigate Nearby→map→Details→back | Query state and station identity preserved; markers and map handoff correct | — | NOT RUN | High | Yes |
| F04 | Logged-in user | Open report; interrupt response; repeat without editing; then change fuel/status/GPS | Stable key/exact payload on unchanged retry; new intention after material change; button gated | — | NOT RUN | High | Yes |
| F05 | Logged-in user | Create station; lose response; retry unchanged; edit/review; inspect possible duplicates | Original station recovered; changed payload new key; confirmation semantics retained | — | NOT RUN | High | Yes |
| F06 | Slow delayed requests | Switch account while profile/history/report/queue/admin responses pending | No obsolete result overwrites new account; private state clears immediately | — | NOT RUN | Critical | Yes |
| F07 | Network switch controls | Trigger timeout, connection loss, 409, 422, 401, 403 and 503 via isolated server | Meaningful distinct errors; input preserved; no automatic write loop | — | NOT RUN | High | Yes |
| F08 | Admin/ordinary accounts | Check Profile entry, direct route, reason validation, cancel/confirm, list refresh | Backend profile controls entry; all actions confirm reasons; revocation handled | — | NOT RUN | High | Yes |
| F09 | Dynamic catalog and pending suggestion | Submit missing offering; revisit/restart; approve separately then refresh | Pending is not reportable; approved offering appears UNKNOWN until real report | — | NOT RUN | High | Yes |
| F10 | Hidden contributions | Refresh public details/gallery and own history; reopen old public image URL | Public content removed; own labels/totals retained; no URL bypass | — | NOT RUN | Critical | Yes |
| F11 | No results/backend failure | Inspect discovery/history/gallery/queue/admin loading, empty, error and retry states | No infinite spinner; usable recovery and preserved valid input | — | NOT RUN | Medium | Yes |
| P01 | Successful report; selected camera/gallery image | Interrupt first upload, inspect Profile queue | Report ID/account and durable copied image/attempt metadata retained | — | NOT RUN | High | Yes |
| P02 | Pending upload | Terminate app process, remove temporary picker copy if safely possible, relaunch as owner | Durable photo restored and retryable; no dependency on temporary camera path | — | NOT RUN | High | Yes |
| P03 | Pending upload; backend received image but response lost | Retry manually repeatedly and concurrently | One backend evidence row/file; recovered ID; queue/file removed on success | — | NOT RUN | High | Yes |
| P04 | Missing app-controlled photo file in isolated device test | Open queue and retry | Terminal missing-file status; meaningful discard recovery; no uncontrolled retry | — | NOT RUN | Medium | Yes |
| P05 | Invalid/deleted/inaccessible/hidden report or rejected image | Retry against isolated endpoint returning 403/404/409/413/415/422 | Permanent rejection shown; no indefinite retry; original report unaffected | — | NOT RUN | High | Yes |
| P06 | Expired/refreshing session and pending photo | Retry, restore authentication, retry as original account | Token refresh/auth required handled; no stored tokens in queue | — | NOT RUN | Critical | Yes |
| P07 | A and B each have pending uploads | Logout A, browse guest, login B, then login A | Only current account items shown; no cross-account automatic uploads; A recovers its queue | — | NOT RUN | Critical | Yes |
| P08 | Pending upload | Confirm discard; repeat after missing file | Only local item/file removed; server report/accepted evidence remain | — | NOT RUN | High | Yes |
| P09 | Upload in progress | Terminate app; relaunch; retry; switch account before delayed response | Upload recovers with existing one-photo guarantee; obsolete state not exposed | — | NOT RUN | High | Yes |
| P10 | Isolated storage and DB fault injection | Fail copy, storage save, DB image insert, uncertain commit; inspect files/rows | Known failures compensate safely; no referenced file deleted; crash windows documented | — | NOT RUN | High | No |
| P11 | Pending local data | Inspect Drift schema/records and app storage retention behavior | Account/report metadata only; no tokens/admin credentials; discard/uninstall policy documented | — | NOT RUN | Critical | Yes |
| A01 | Latest APK and reachable local API | Install/update without clearing app data; launch | App opens, existing local sessions/queue migrate safely; build hash recorded | — | NOT RUN | High | Yes |
| A02 | Fresh location permissions | Deny, grant, permanently deny, open settings and retry | Appropriate recovery; guest browsing remains usable | — | NOT RUN | High | Yes |
| A03 | Device location controls | Disable/enable services; move indoors/outdoors; acquire accuracy above/below 35 m | Bounded timeout and precise-GPS requirement; no weaker threshold | — | NOT RUN | High | Yes |
| A04 | Real camera/gallery permissions | Capture/select/cancel/deny/restore; oversized/invalid file; rotate/pause app | Correct native selection and validation; no lost accepted report | — | NOT RUN | High | Yes |
| A05 | Real Supabase accounts | Register, verify immediate session and optional callback, login, edit name, restart, logout | Real callback/session/profile behavior; no metadata role escalation | — | NOT RUN | High | Yes |
| A06 | Real expiring session | Allow token expiry, refresh, interrupt network, reconnect | Actual refresh and restoration observed; private state remains isolated | — | NOT RUN | Critical | Yes |
| N01 | Real OSM station locations | Visit each imported listing and compare name/brand/center/entrance | Existence/location inaccuracies recorded; none automatically verified | — | NOT RUN | High | Field |
| N02 | Actual known fuel offerings | Compare catalog/display with observed offered products | No assumed petrol/diesel; unknowns remain until reviewed evidence establishes offering | — | NOT RUN | High | Field |
| N03 | Real Nerul route between stations | Search and distance-sort, apply filters, map handoff and open Details | Useful nearest order, stable identity, correct source/trust and attribution | — | NOT RUN | High | Field |
| N04 | On-site GPS ≤35 m and actual stock observation | Submit truthful report; inspect history/current state/profile; repeat within five minutes | Correct geo status, availability/freshness, totals and duplicate conflict | — | NOT RUN | High | Field |
| N05 | Permitted real photograph | Capture/upload; inspect public gallery and personal history; exercise interruption/retry | Normalized evidence visible only when eligible; no extra report/photo from retry | — | NOT RUN | High | Field |
| N06 | Genuine unmapped station encountered | Review map candidates, confirm distinct if appropriate, contribute accurate station | One unverified station, accurate ownership/fuels, no fabricated stock | — | NOT RUN | High | Field |
| N07 | Legitimate missing offering and approved admin account | Suggest missing fuel; admin checks facts and decides; inspect public UNKNOWN offering | Reviewed fact becomes offering; no fabricated report/GPS/time | — | NOT RUN | High | Field |
| N08 | Authorized review of actual station facts | Verify/revoke with reason after inspection; test content moderation only in isolated/designated environment | Explicit trust decision/audit; public filters update; original data preserved | — | NOT RUN | High | Field |
| E01 | Guest installation | Discover an existing station via Nearby/Map | Public station discovery succeeds | — | NOT RUN | High | Yes |
| E02 | E01; real account | Register without confirmation or sign in | Verified session and independent local profile | — | NOT RUN | High | Yes |
| E03 | E02 | Visit selected real Nerul station; open Details | Correct station identity/location/source/trust | — | NOT RUN | High | Field |
| E04 | E03; precise GPS and true observation | Submit accurate availability | Accepted once with correct verification/current state | — | NOT RUN | High | Field |
| E05 | E04; permission to photograph | Upload evidence; interrupt/retry if appropriate | One associated photo, durable retry if needed | — | NOT RUN | High | Field |
| E06 | E04/E05 | Open report in station history/gallery | Correct report/items/times/evidence | — | NOT RUN | High | Yes |
| E07 | E06 | Open Profile statistics/personal histories | Correct own submitted totals and relationships | — | NOT RUN | High | Yes |
| E08 | E03; actual missing offering | Suggest fuel from dynamic catalog | Pending review, no immediate established fuel | — | NOT RUN | High | Field |
| E09 | E08; authorized administrator | Review factual suggestion and approve with reason | Atomic decision, offering and audit | — | NOT RUN | High | Yes |
| E10 | E09 | Refresh station discovery/details | Newly established offering starts UNKNOWN without synthetic report | — | NOT RUN | High | Yes |
| E11 | E10; on-site stock observation | Report real availability for new offering | Correct availability/history using existing GPS rules | — | NOT RUN | High | Field |
| E12 | Isolated/designated contribution and admin | Hide report and photo; inspect audit | Reversible changes preserve geography/ownership/history | — | NOT RUN | High | Yes |
| E13 | E12 | Refresh discovery, details, history, gallery and direct URL; restore | Fallback/UNKNOWN and visibility correct; restoration works | — | NOT RUN | Critical | Yes |
| E14 | Signed-in user | Log out with pending/private data present | Private visible state clears immediately | — | NOT RUN | Critical | Yes |
| E15 | E14 | Continue browsing Map/Nearby/Details/gallery | Guest experience remains functional | — | NOT RUN | High | Yes |
| E16 | E14; second account available | Open private routes as guest/B; re-login original account | Access protected; no cross-account state; original pending queue recoverable | — | NOT RUN | Critical | Yes |

## Additional deployed checks

| ID | Preconditions | Steps | Expected | Actual | State | Severity | Device |
|---|---|---|---|---|---|---|---|
| D01 | New external test address | Register and immediately contribute to an approved test fixture | Session or direct password login without email link | — | NOT RUN | High | Yes |
| D02 | Confirmed and previously unconfirmed accounts | Log in separately, refresh, restart and sign out | Existing identities preserved, record unconfirmed behavior and reject unauthorized access | — | NOT RUN | Critical | Yes |
| D03 | Registration screen | Read notice and attempt duplicate signup | Ownership and recovery limitations clear, no false verified badge | — | NOT RUN | High | Yes |
| D04 | Release APK and two phones | Verify SHA-256, signing identity and update compatibility before installation | Approved APK installs with expected package, data and certificate continuity | — | NOT RUN | High | Yes |
| D05 | Mobile data and Wi-Fi | Disconnect USB, power off laptop, browse map and profiles on each network | Independent operation demonstrated on both networks | — | NOT RUN | High | Yes |
| D06 | Idle Render service | Wait at least 15 minutes then launch and test network loss and retry | Bounded startup, manual recovery, no duplicate writes | — | NOT RUN | High | Yes |
| D07 | Camera and gallery | Upload authorized photos from both sources and inspect normalized metadata | Each file at most 2,000,000 bytes with corrected orientation and no EXIF | — | NOT RUN | High | Yes |
| D08 | Private bucket | Try ordinary direct list, read, write and delete then use backend gallery | No direct access, only eligible photos visible | — | NOT RUN | Critical | Yes |
| D09 | Disposable fixture only | Hide, inspect usage and restore | Object retained and counted, public bytes hidden then restored | — | NOT RUN | High | Yes |
| D10 | Approved disposable evidence | Cancel then confirm deletion with reason and compare bucket plus dashboard | No action on cancel, actual object absent and tracked bytes reclaimed after success | — | NOT RUN | Critical | Yes |
| D11 | Deleted photo | Replay upload and queued retry, try admin restore and both byte URLs | No resurrection or bytes, report, fuel items and location status unchanged | — | NOT RUN | Critical | Yes |
| D12 | Audit access | Review pending and completion events and try as ordinary user | Actor, time and reason retained privately | — | NOT RUN | Critical | Yes |
| D13 | Isolated failed storage | Interrupt removal, restart, retry and race two operators | Hidden while pending, counted until absent, one completion | — | NOT RUN | Critical | Yes |
| D14 | Controlled small test budget | Compare dashboard to inventory and exercise 80% and 95% thresholds | Correct estimate and warnings with no automatic removal | — | NOT RUN | High | Yes |
| D15 | Near capacity | Race uploads, free approved fixture space and retry original queued photo | 507 retains report and queue, one recovery in correct account | — | NOT RUN | High | Yes |
| D16 | Restart after writes | Restart backend and inspect IDs, photos, admin rights and receipts | Durable state and exact replay | — | NOT RUN | High | Yes |
| D17 | Approved quiet test dataset | Run full, database and evidence backups then verify, remove one disposable copy and recheck | Checksums and missing-file detection work, no previous archive lost | — | NOT RUN | High | No |
| D18 | New isolated restore target | Restore reviewed archive and compare relationships and latest deletion ledger | No resurrected or public hidden content, subject mappings reconciled | — | NOT RUN | Critical | No |
| D19 | Release candidate | Rerun all failed or changed cases and 10.5A regression suite, check dashboards | No high, critical, privacy or security defects, zero charges and recorded sign-off | — | NOT RUN | Critical | No |
