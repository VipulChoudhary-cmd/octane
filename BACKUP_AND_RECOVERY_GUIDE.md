# Manual backup and recovery

Run from D:\octane\backend on Windows. The app does not need the laptop between backups. Use an encrypted BitLocker volume or established encrypted container, restricted to the operator. The utility applies a user-only Windows ACL to new folders. Encryption must be verified separately. Do not archive credentials with dumps. No cloud restore, bulk download of unapproved evidence or destructive operation is authorized by this guide.

## Manual commands

Install requirements.txt into .venv. Local mode needs the running Compose services and published loopback PostgreSQL port. Cloud mode needs matching or newer PostgreSQL client tools using the bundled Supabase database CA, pg_dump and pg_restore on PATH, verified session pooler access, private environment variables from DEPLOYMENT_GUIDE.md and an approved bucket. Confirm the selected project and server version. Use a read-only backup login where possible. Never put a password in command arguments. The reviewed cloud schema is octane. Managed auth and storage schemas are excluded.

~~~powershell
$python='.venv\Scripts\python.exe'
$target=@('--target','local','--host','127.0.0.1','--database','octane')
# Only after authorization, replace the target and load private cloud settings.
# $target=@('--target','cloud','--host','HOST','--database','postgres')
& $python -m scripts.backup reconcile @target
& $python -m scripts.backup full @target --path D:\Octane_Backups
& $python -m scripts.backup database @target
& $python -m scripts.backup evidence @target
& $python -m scripts.backup verify --path D:\Octane_Backups\TIMESTAMP
& $python -m scripts.backup list --path D:\Octane_Backups\TIMESTAMP
~~~

The program writes a new UTC folder. A complete full run contains database.dump (pg_dump custom archive), evidence with original flat object names, manifest.json with IDs, relationships, sizes and hashes, report.json with start/end and reconciliation, checksums.json and COMPLETE. Check exit status and run verify. Missing markers, failed downloads, unexpected files, schema failures and checksum mismatches require investigation. Never promote an incomplete folder by hand. Restart into a new folder. SHA-256 detects accidental corruption. Keep an independently protected copy of the manifest digest for tamper detection.

Reconcile reads database metadata and the configured bucket listing. It reports missing, orphaned, invalid, retained, pending, mismatched size and wrong-bucket records. No cleanup occurs. Resolve pending operations in Administrator review → Photographic evidence → PENDING → Retry deletion, with explicit authorization. Check provider status and repeat reconciliation before classifying orphans. Never delete on a transient error. Pending deletion blocks a complete evidence backup until reviewed. Hidden photographs are included, deleted photographs excluded. Capacity reservations use transaction locks and have no persistent stale rows.

Run during a quiet interval. Metadata is compared before and after download. Writes between the dump and object reads can still create inconsistencies. Database-only backups cannot recover photo bytes. Evidence-only backups cannot reconstruct profiles or reports.

## Isolated recovery

Restore only after approval to a newly created, empty, isolated target with the same major PostgreSQL version and compatible PostGIS. Ensure the target name does not exist and stop on any error. For local Compose archives use the following PowerShell sequence, checking each exit code. The schema filter avoids attempting to recreate public.

~~~powershell
docker cp D:\Octane_Backups\TIMESTAMP\database.dump octane_postgres:/tmp/review.dump
docker compose exec -T db createdb -U postgres NEW_REVIEW_test
if ($LASTEXITCODE) { throw 'Target must be new' }
docker compose exec -T db psql -U postgres -d NEW_REVIEW_test -v ON_ERROR_STOP=1 -c 'CREATE EXTENSION postgis; CREATE EXTENSION "uuid-ossp";'
if ($LASTEXITCODE) { throw 'Extension check failed' }
docker compose exec -T db pg_restore --exit-on-error --schema=public --no-owner --no-privileges -U postgres -d NEW_REVIEW_test /tmp/review.dump
~~~

For an approved cloud-schema archive use a new isolated local database, create extensions and install postgis and uuid-ossp into extensions, then use pg_restore without the public filter so the archive creates octane. Reapply reviewed permissions. Compare table counts, subject UUIDs, relationships, roles, provenance, spatial queries, migration head, receipts, view eligibility, audit and file metadata. Never use clean, reset or a restore over an active project.

For an approved individual recovery **keep public access disabled**. Compare the historical manifest against the newest trusted deletion, moderation and report history. If a newer ledger is unavailable, quarantine all affected files. Exclude tombstones and pending deletions regardless of backup date. Keep hidden objects private. After approval, copy only the reviewed missing object to a separate private recovery area:

~~~powershell
Copy-Item -LiteralPath D:\Octane_Backups\TIMESTAMP\evidence\KEY -Destination D:\Octane_Recovery\KEY -ErrorAction Stop
Get-FileHash D:\Octane_Recovery\KEY -Algorithm SHA256
~~~

Use a new empty recovery folder. Verify the checksum, then use Storage dashboard Upload only for a reviewed missing key in an isolated private bucket with overwrite disabled. Reconcile with recovered metadata. Check public 404s for hidden/deleted content and authorized review before allowing any promotion. No automatic resurrection or live overwrite.

## Limits and retention

[Supabase backups](https://supabase.com/docs/guides/platform/backups) do not include object bytes. [Auth migration](https://supabase.com/kb/troubleshooting/migrating-auth-users-between-projects) is a separate privileged procedure involving identities and password hashes. This tool excludes them by design. Preserve the existing project, signing configuration, redirect URLs, provider settings, subject mappings and administrator review history. Never match identities by email. Recovery into a replacement project is unverified.

Run weekly and before significant changes. A weekly schedule risks losing roughly seven days of updates. Keep four weekly generations plus a pre-migration copy if encrypted space permits. The measured local dump was 42,981 bytes with zero photographs. At the configured cap four fully populated copies could approach 4 GB of images alone. Review available space and older private copies manually. Removed evidence may survive in earlier backups, downloaded copies and device caches. Do not delete prior backups automatically. Back up the signing key immediately after creation and configuration after each change, with separate protection for passwords.
