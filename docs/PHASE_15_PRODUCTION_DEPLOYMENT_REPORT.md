# Phase 15 production release · 16 December 2026

## Release record

[GitHub main](https://github.com/synkline/octane/tree/main) started at f6cc7ed2d2547a5e2d45902ce58b7774ef9439f7. The previous Render deployment was 1adc263c2d76c049544a5e7d0cb036f8fa2bdca7, with the same backend as that starting point. The original signed Android release was 0.1.0+1.

Render now runs [2743734ca15e442859695be7a159c7cf7d345c12](https://github.com/synkline/octane/commit/2743734ca15e442859695be7a159c7cf7d345c12). This includes the earlier Phase 13A theme and fonts, Phase 14 discovery, favourites, offline reads, navigation, reporting and confirmations, Phase 14.5 administration and build 10 refinements. Local captures, project guide exports, signing files, development overlays and APKs stayed outside Git.

The existing octane-nerul Free service uses manual deployment, main, backend/Dockerfile, Uvicorn on the Render port and /ready. Checked all ten expected environment variable names without revealing secrets. The Docker build succeeded. Logs confirmed startup and Live status. Health still reports API version 0.1.0. Identify the backend by the Render commit and schema revision.

## Recovery point and database

Encrypted archive in D:\Octane_Backups\cloud-20261216T004603Z\database.dump.enc. SHA-256 948fd436db156471c72eac9f59e9ec92518d62948a1b0acd6004923bfb0ae763. Retain the separate recovery passphrase. Verified authenticated decryption, archive inventory, full traversal and isolated PostGIS restore with all 12 table counts matched. The restore omitted 113 unsupported column attribute statements in the disposable database only. Rehearsed the upgrade on a second isolated restore.

This is an application schema backup. It includes profiles, roles, audit and evidence references. Managed Auth and private object bytes remain in Supabase and are outside this dump. No replacement project, user import or object mutation occurred.

Executed the SQL from Alembic revisions 20261215_06 and 20261215_07 in order from 20261212_05 through Supabase SQL Editor. A single transaction locked affected tables, checked baseline and revision, created confirmations, expanded receipt scopes, added station and account flags, replaced constraints and updated the availability view for ADMIN reports with optional location. It compared all pre-existing profile fields before commit. Both revisions are forward-only. The runtime received SELECT and INSERT on confirmations and column UPDATE on users.suspended. Verified it cannot update role. The private octane schema excludes anon and authenticated. No changes to managed Auth or storage policies.

Before and after, there were 3 Auth accounts, 3 profiles, 6 stations, 4 reports, 3 image records, 3 objects, 6 receipts and 0 audit events. No confirmation table existed before 06. It now has zero rows. No suspended accounts. **There were zero production administrators before and after deployment.** No account was promoted. To enable administration, the owner must explicitly select and authorize a linked profile. Use the trusted role CLI with privileged database access and a recorded reason, then refresh the profile and verify the dashboard.

## Validation

- Production base URL https://octane-nerul.onrender.com/api/v1. /ready returned true even after all five development containers stopped. /api/v1/health reported production, healthy, database connected and PostGIS available. Fuel catalog and Supabase Auth settings returned 200.
- Nearby queries at 2.5 and 10 km each returned six stations and eight fuel entries through the endpoint used by viewport discovery. Verified six detail responses, four public history records and three accessible images from the private bucket. No fictional submissions.
- Anonymous requests to /admin/overview, /admin/users and /users/me returned 401. API docs and schema returned 404. JWT checks enforce the configured algorithm, issuer, audience and authenticated role. Administrator access rereads the locked database profile. Remote reports use ADMIN provenance, with optional real coordinates and separate evidence. Administrative confirmations are audit events.
- 370 backend tests passed on isolated PostGIS after the final lock adjustment. Runtime locks for remote reporting target the station and offering, avoiding write privileges on the fuel catalog. A separate synthetic test verified ordinary-user denial despite ADMIN metadata, remote attribution, idempotent replay, duplicate rejection, two audit entries, no community count increase and denied replay after suspension or revocation. Flutter analysis was clean and 147 tests passed.
- No authenticated production session was used. Live sign-in, account-specific favourites and dashboard checks remain pending. The local test administrator belongs to the separate development system.

## Rollback and recovery

Pause writes and preserve a fresh database and object snapshot if a regression appears. Check Render logs, actual revision, access grants and health. Prefer a forward correction on 07. The old build expects 05 and may mishandle nullable locations, ADMIN provenance and suspended users. Do not roll back the binary alone or run a lossy downgrade. If recovery is required, decrypt and verify the archive against the checksum, restore to isolated PostGIS with extensions, compare UUIDs, roles, audit, receipts, evidence links and deletion records, and reconcile all later writes and private objects. Follow BACKUP_AND_RECOVERY_GUIDE.md. Obtain approval before switching targets. Pair a recovered 05 database with 1adc263 and a compatible client only after reconciliation. Never overwrite live data. Recheck readiness, history, permissions and images before reopening writes.

## Android release and independent verification

[Render deployment](https://dashboard.render.com/web/srv-dceni0mk1f9s73atditg/deploys/dep-dcgu3ac0916s7399q9gg) succeeded. The subsequent documentation commit is separate from the deployed binary.

Universal release APK at D:\octane\output\Octane-Production-Phase15.apk, 95,820,894 bytes, version 0.2.0+11, package com.example.octane. SHA-256 d72a4028c9efb1f891b303711c4e7d8c74b5b4134a56a0ff1a1e6080b59f1d71. Android signature verified against the archived production APK and original signing certificate 36ddc1364e51ce11bb50aeb3247b1a9205c41c1a9e54d0d1605ba7cfc97353da. Confirmed non-debuggable release, cleartext disabled, original callback, HTTPS API and production Auth defines in all three native app libraries. No known local development endpoints were found there. Flutter emitted nonfatal font and compiler warnings. The app source has no direct CupertinoIcons references.

Transfer the APK privately to Android, open in Files, allow installation from that source temporarily, choose Update or Install, then revoke the temporary permission. Preserve pending uploads. If Android reports a signature conflict, stop and check the installed certificate. Do not uninstall to bypass it. Octane Local 14.5 has a different package ID and data.

No device was connected for installation or ADB mapping verification. USB is optional for installation diagnostics. No local services, forwarding or debugging are required for use. With the laptop off, open Octane on Wi-Fi, sign in with the existing production account, check stations, map markers, fuel availability, history and favourites. Turn Wi-Fi off and refresh over cellular. Check the administrator dashboard only after an authorized role grant. Field checks remain open for a genuine in-range community report, live camera evidence and external navigation.
