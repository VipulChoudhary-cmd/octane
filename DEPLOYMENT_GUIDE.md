# Octane controlled deployment

Updated 12 December 2026. Supabase setup and pilot import are live. Skip initial setup and import for this project. See the [checkpoint](PHASE_11_IMPLEMENTATION.md). The [hosted backend](https://octane-nerul.onrender.com/ready) runs 1adc263 on Render Free. Use only approved testers. No card, subscriptions, automatic paid overages or artificial keep-alive traffic. Stop if asked to authorize a charge or enter a payment method.

## Free service checks

| Service | Published limits and operational consequence |
|---|---|
| [GitHub Free](https://docs.github.com/en/repositories/creating-and-managing-repositories/about-repositories) | Private repositories are supported. Use synkline/octane, grant the Render app access only to this repository. No Actions required. |
| [Render](https://render.com/docs/free) and [outbound traffic](https://render.com/docs/outbound-bandwidth) | One Free web service, 750 workspace hours/month. [512 MB and 0.1 CPU](https://render.com/articles/from-side-project-to-production-scaling-your-first-app). Sleeps after 15 idle minutes. Allow about a minute to wake. Hobby includes 5 GB outbound/month. Without payment details, bandwidth exhaustion suspends service, build allowance exhaustion blocks deployments. Check Billing and Usage for workspace limits, build minutes and existing cards before deploy. |
| [Supabase Free](https://supabase.com/pricing) | Two active projects, pause after a week of inactivity, 500 MB database, 1 GB files, 5 GB regular and 5 GB cached egress, 50,000 monthly active users. Check organization Usage for shared consumption and other buckets. Pause uploads or lower the application budget before limits. Monitor email limits separately. |
| [OpenFreeMap](https://openfreemap.org/) | Public Liberty style, free without a key or published request cap. Leave native map attribution and [OpenStreetMap credit](https://www.openstreetmap.org/copyright) intact. Preserve ODbL provenance and review redistribution obligations before sharing extracts. |
| [Android](https://docs.flutter.dev/deployment/android) | Self-managed signing and manual APK installation. No Play publishing. |

These are documentation checks. Account eligibility, inactivity, quota headroom and any account verification have to be confirmed in the signed-in dashboards. Do not assume uninterrupted service. If paused, restore Supabase in the project dashboard, then check readiness and data before reopening testing.

## Local workflow

From D:\octane, keep the existing ignored .env. Run `docker compose up -d --build`, check `docker compose ps`, then `Invoke-RestMethod http://localhost:8000/ready`. Local Compose uses its existing volumes, filesystem adapter, port 8000 and development reload. The default emulator API is http://10.0.2.2:8000/api/v1. Never use a hosted database as TEST_DATABASE_URL. Existing installations need a backup before `docker compose exec -T backend alembic upgrade head`. Empty local Compose volumes use the development initialization SQL with seeds. Never send those seeds to Supabase.

## Approvals and source

Review PHASE_10_5A_ACCEPTANCE_REPORT.md, resolve red cases and confirm repository access. GitHub initially returned public. After the owner's privacy change the anonymous API returned 404 and Git initially returned 403. A later authenticated remote read succeeded with the same HEAD as local main. Do not make the repo public to get around authorization. Confirm the private badge, correct owner and a successful authenticated remote read. Do not replace origin. Recheck staged content and secrets immediately before committing.

Only after separate commit and push approvals, from the project root, with no unrelated changes present:

~~~powershell
git -c safe.directory=D:/octane status --short
git -c safe.directory=D:/octane diff --check
git -c safe.directory=D:/octane add -- .gitignore .env.example backend mobile docker-compose.yml render.yaml README.md PROJECT_CONTEXT.md PROJECT_PROGRESS_AND_ROADMAP.md PHASE_10_5_TESTING_PLAN.md PHASE_10_5A_ACCEPTANCE_REPORT.md PHASE_11_IMPLEMENTATION.md DEPLOYMENT_GUIDE.md BACKUP_AND_RECOVERY_GUIDE.md PHASE_12_TESTING_PLAN.md
git -c safe.directory=D:/octane diff --cached --stat
git -c safe.directory=D:/octane diff --cached --check
git -c safe.directory=D:/octane commit -m "Prepare controlled Octane deployment, private evidence management and backups"
git -c safe.directory=D:/octane push origin main
~~~

## Supabase project and Auth

Use the existing Free project matching the mobile Supabase URL. Compare the project reference with Dashboard → Connect. Confirm ownership, current quotas, PostgreSQL version, JWT signing algorithm and backups privately. Never paste secrets into chat or include them in screenshots.

After explicit live Auth approval, in Authentication → Sign In / Providers → User Signups enable new users, turn off **Confirm email**, leave anonymous Auth disabled, save, and verify the Email provider remains enabled. Check the [current settings](https://supabase.com/docs/guides/auth/general-configuration). This implicitly confirms addresses internally. It does not demonstrate ownership. Anyone may claim or mistype someone else's address. Do not grant roles by email. Keep provider rate limits and monitor signups. [Default SMTP](https://supabase.com/docs/guides/auth/auth-smtp) is team-only and limited to two messages/hour, so automated recovery may fail. No SMTP, provider change or bulk account update is included.

Use one approved non-team test address. Verify registration gives a session or immediate password login, a profile keyed by the signed subject, and 403 for admin. Log out, log in with a previously confirmed user, restart and refresh. Separately try an existing unconfirmed test account and record observed behavior. Do not assume retroactive confirmation. Test guest reads and rejected writes. Retain deep-link compatibility.

## Database setup

Choose Connect → Session pooler (IPv4, port 5432) and copy credentials privately. [Connection modes](https://supabase.com/docs/guides/database/connecting-to-postgres) distinguish persistent sessions from transaction pooling. The latter is unsuitable for the current prepared-statement assumptions. Direct IPv6 is an option only on compatible networks. [Nano defaults](https://supabase.com/kb/troubleshooting/how-to-change-max-database-connections-_BQ8P5) are 60 direct connections and 200 pooler clients. Check actual limits. SQLAlchemy uses three pooled connections plus one overflow, pre-ping, 300 s recycle, 8 s connect/pool and 20 s command timeouts. Require TLS certificate and hostname verification. Never disable verification to resolve errors.

Use an isolated shell in backend with the project virtual environment and private environment injection. For cloud operations set ENVIRONMENT=production, DEBUG=false, DATABASE_URL=postgresql+asyncpg://USER:ENCODED_PASSWORD@HOST:5432/postgres, SUPABASE_URL, SUPABASE_JWT_ALGORITHM, STORAGE_PROVIDER=supabase, STORAGE_BUCKET=octane-evidence and STORAGE_SECRET. Use percent encoding and no query string. The database clients use the public [Supabase Root 2021 CA](https://supabase-downloads.s3-ap-southeast-1.amazonaws.com/prod/ssl/prod-ca-2021.crt) in backend/app/core/supabase-prod-ca-2021.crt. Review [Supabase TLS guidance](https://supabase.com/docs/guides/platform/ssl-enforcement) and refresh the CA before 26 April 2031 or on provider rotation. Keep it scoped to database connections. Do not change the local .env. Migration credentials need DDL rights and must stay off Render. Use a separate restricted runtime login. Set SUPABASE_JWT_SECRET privately only for legacy HS256. Use the actual algorithm, issuer and authenticated audience.

For a **new project only**, after database approval and a verified backup, enable [PostGIS](https://supabase.com/docs/guides/database/extensions/postgis) and uuid-ossp in extensions. Check the extension schemas. Stop for review if octane already contains unfamiliar objects. Run:

~~~powershell
.venv\Scripts\python.exe -m scripts.bootstrap cloud postgres HOST
~~~

This installs a private octane schema and nine catalog rows, then runs Alembic. The first revision assumes images already exists. The historical profile FK cleanup now resolves users against the isolated search path. Only octane and extensions belong on the app search path. If migration fails, inspect the revision before retrying. Never reset the project. Keep octane out of exposed Data API schemas. No global RLS changes. In SQL Editor, after approval and creation of a dedicated non-owner, non-superuser login without BYPASSRLS or inherited admin privileges, grant only necessary rights:

~~~sql
GRANT USAGE ON SCHEMA octane, extensions TO octane_runtime;
GRANT SELECT ON ALL TABLES IN SCHEMA octane TO octane_runtime;
GRANT INSERT, UPDATE(email,updated_at) ON octane.users TO octane_runtime;
GRANT INSERT, UPDATE ON octane.images, octane.availability_reports,
 octane.fuel_stations, octane.station_fuel_types, octane.fuel_suggestions TO octane_runtime;
GRANT INSERT ON octane.availability_report_items, octane.contribution_receipts, octane.moderation_audit TO octane_runtime;
-- For a new installation only. The live pilot and latest archive already include this guard.
CREATE FUNCTION octane.runtime_profile_guard() RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = pg_catalog AS $$
BEGIN
  IF current_user = 'octane_runtime' OR session_user = 'octane_runtime' THEN
    NEW.role := 'USER';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION octane.runtime_profile_guard() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER runtime_profile_guard BEFORE INSERT ON octane.users FOR EACH ROW EXECUTE FUNCTION octane.runtime_profile_guard();
SELECT current_setting('server_version'), extensions.postgis_version(), version_num FROM octane.alembic_version;
SELECT has_schema_privilege('anon','octane','USAGE'), has_schema_privilege('authenticated','octane','USAGE');
~~~

Expect both privilege checks false. Check view, function, sequence and default grants, then probe Data API reads and writes with public and ordinary credentials. Confirm runtime session search path, geographic queries, receipt replay, locks, moderation and reconnect on the actual host. Stop if clients can bypass FastAPI.

## Reviewed migration only

Skip this transfer on the existing pilot. For a fresh empty target, run from backend using local development settings and a new restricted export path outside Git. Select loopback by setting DATABASE_URL privately to the published development database if needed. Review the export and its SHA-256. After explicit approval switch to the isolated cloud migration environment above.

~~~powershell
.venv\Scripts\python.exe -m scripts.stations_transfer export localhost octane D:\Octane_Backups\review.json
.venv\Scripts\python.exe -m scripts.stations_transfer cloud HOST postgres D:\Octane_Backups\review.json --approved-hash APPROVED_SHA256
~~~

Only the four unverified OSM stations, four provenance records and one supported association are eligible. Destination stations must be empty. The transaction checks exact CSV round trip and geographic range. No local account is selected for transfer. Reconcile the one local subject with Supabase before deciding separately whether its existing UUID/profile must move. Do not let new profile provisioning preempt this review. Do not run the importer on startup.

## Private objects and deployment

After bucket approval open Storage → New bucket, name it octane-evidence, keep Public off, disable object versioning and set the size limit to at least 2,000,000 bytes. Restrict MIME to JPEG, PNG and WebP. Review all storage.objects policies for overly broad access. Ordinary accounts must fail direct list/read/write/delete. The backend uses a server-only key and [private retrieval](https://supabase.com/docs/guides/storage/serving/downloads). Verify object absence and dashboard usage after deleting only an authorized disposable fixture. Signed URLs are unnecessary.

After publishing approval open Render → New → Blueprint, authorize only the existing private repository and review [render.yaml](render.yaml) against the [Blueprint reference](https://render.com/docs/blueprint-spec). Confirm one Free Docker web service, backend root, Dockerfile, manual deploy, no disk, no other resources. Enter the private runtime values above. Review quota headroom and lower STORAGE_CAPACITY if necessary. Stop if a card is required. Confirm HTTPS /ready returns ready=true at revision 20261212_05, /api/v1/health?check_db=false returns alive, and /health checks PostGIS. Inspect Render logs without posting sensitive values. Use Manual Deploy → Deploy latest commit only after review. Roll back compatible code if necessary, preserve the forward-only deletion history.

Run guest search, details and authorization failures, real JWT login, admin denial and approved test-admin checks, private upload, hide/restore, pending retry, permanent deletion and backup verification. Restart the service and recheck IDs and object bytes. After real idle time measure first response over mobile data. The release client attempts readiness twice with 12 s connection and 75 s receive limits and offers manual retry. Writes remain user-controlled. Check DNS, Render state, Supabase pause, pooler TLS, revision, bucket policy and quotas in that order.

## Role and Android operations

Run the following from the appropriate trusted backend environment. Independently match subject UUID to the approved tester. Grant or revoke only with approval.

~~~powershell
python -m scripts.manage_administrators list
python -m scripts.manage_administrators show --user-id PROFILE_UUID
python -m scripts.manage_administrators grant --user-id PROFILE_UUID --reason "Authorized controlled test administrator"
python -m scripts.manage_administrators show --user-id PROFILE_UUID
python -m scripts.manage_administrators revoke --user-id PROFILE_UUID --reason "Controlled testing completed"
~~~

The first release uses an RSA 3072-bit PKCS12 key. The private working copy is D:\Octane_Signing\octane-release.p12 and the second verified copy is D:\Octane_Backups\signing\octane-release.p12. These are on the same laptop. Keep a separate encrypted copy off-device, with the signing passphrase stored separately. Preserve this key for every update. Certificate SHA-256 is 36ddc1364e51ce11bb50aeb3247b1a9205c41c1a9e54d0d1605ba7cfc97353da.

On the original workstation, run the following from the project root. The local helper requires the existing pair and prompts privately for the signing passphrase. It passes OCTANE_RELEASE_STORE and OCTANE_RELEASE_PASSWORD to the build process only. The helper and release settings are local and excluded from Git. The Gradle project also accepts an ignored android/key.properties in a private build environment. Never include server credentials in Dart settings. The release settings contain only API_BASE_URL, SUPABASE_URL and SUPABASE_CLIENT_KEY.

~~~powershell
backend\.venv\Scripts\python.exe .local\sign_release.py
$apk='mobile/build/app/outputs/flutter-apk/app-release.apk'
Get-FileHash $apk -Algorithm SHA256
apksigner verify --verbose --print-certs $apk
~~~

Use the Android SDK build-tools apksigner. With device authorization pull the installed base APK to an ignored directory and compare certificate hashes. A debug certificate generally cannot accept a release-signed update. Check Profile → Pending uploads for every account first. Uninstalling can erase Drift, pending photos and sessions. Do not uninstall or replace keys without separate approval. On a clean tester device open the verified APK using Files and permit installation from that source temporarily. On matching certificates use adb install -r with an increased version code. Keep the universal APK for the pilot unless split-per-ABI builds are verified.

Limited smoke only with permission: install, test Wi-Fi, guest map and nearby, registration and existing login, restart, disconnect USB, stop local services, power off laptop, disable Wi-Fi and verify on mobile data. Record all results separately from comprehensive Phase 12.
