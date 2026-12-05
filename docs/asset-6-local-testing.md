# Asset 6 — local Supabase testing runbook

This runbook uses a local Supabase stack only. It does not link to, migrate, seed, or modify the connected CH Business Services cloud project.

## Why the bootstrap step is required

The Asset 6 migrations depend on the existing CH application baseline:
- `public.app_role`
- `public.user_roles`
- `public.has_role(uuid, public.app_role)`

That baseline currently lives in `drizzle/migrations/`, not in `supabase/migrations/`. A clean local Supabase database must therefore receive the Drizzle baseline first, followed by the two Asset 6 Supabase migrations. Do not copy the baseline into the production Supabase migration directory: the cloud project already has existing schema objects and its migration history is not authoritative.

## Prerequisites

- Docker Desktop installed and running.
- Node.js and npm installed.
- Supabase CLI installed (use the official Supabase CLI installation instructions).
- Repository checked out locally.

## Start a local Supabase stack

From the repository root, on the `feature/client-delivery-system` branch:

```bash
git status --short --branch
supabase --version
docker info
supabase start
```

If Docker is not running, stop here and start Docker Desktop. Do not substitute the connected cloud project.

## Bootstrap the existing CH application schema

The local Supabase database is available on the default Postgres port 54322. Apply the existing baseline migrations in order:

```bash
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v ON_ERROR_STOP=1 -f drizzle/migrations/0000_migration.sql
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v ON_ERROR_STOP=1 -f drizzle/migrations/0001_harden_inquiry_and_role_grants.sql
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v ON_ERROR_STOP=1 -f drizzle/migrations/0002_has_role_caller_only.sql
```

Then apply only the Asset 6 Supabase migrations to the local database:

```bash
supabase migration up --local
```

The expected Asset 6 migration files are:
- `20261204170000_client_delivery.sql`
- `20261204180000_finalize_delivery_file_version.sql`

If the baseline or either Asset 6 migration fails, stop and preserve the error output. Do not try the same SQL against the cloud project.

## Confirm the local schema

Run:

```bash
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v ON_ERROR_STOP=1 -c "select to_regclass('public.organizations'), to_regclass('public.projects'), to_regclass('public.project_files'), to_regclass('public.project_file_versions');"
```

All four results should be non-null. Confirm the private Storage bucket:

```bash
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v ON_ERROR_STOP=1 -c "select id, public, file_size_limit from storage.buckets where id = 'ch-client-delivery';"
```

The bucket should be private (`public = false`) and capped at 26,214,400 bytes.

## Create synthetic test identities

Use the local Supabase Studio Auth panel (shown by `supabase status`) to create only synthetic accounts. Do not use real client emails, customer files, or production credentials.

Create:
- one CH owner account using the existing local owner allowlist email `office@chbusinessservices.pro` only if you control that local test identity; otherwise add a dedicated synthetic owner email to the local-only allowlist before confirming it;
- Client A admin, contributor, and billing-only users;
- Client B admin;
- one contractor.

The CH owner must receive the `admin` row in `public.user_roles`. Verify this locally before testing the organization-creation RPC. Assign Client A contributor and contractor to only one Client A project. Keep Client B in a separate organization.

Do not insert real customer information. Use clearly synthetic organization/project names and documents.

## Test execution and release gate

Use `docs/asset-6-security-test-matrix.md` as the acceptance checklist. Test both successful access and negative access for every role. In particular:
- Client B must never read Client A data.
- Client billing users must not read project scope, tasks, milestones, or files.
- Client roles must not read `owner_prep` content or internal notes.
- Contractors and client contributors must be restricted to assigned projects.
- Approval decisions must bind to the exact current file version.
- Storage reads and writes must be private, path-scoped, MIME-checked, and size-limited.
- Direct membership writes and self-role escalation must fail.

After local database tests, run application checks:

```bash
npm ci
npm run lint
npm run test
npm run build
```

A passing local migration is not sufficient for release. Do not invite clients, upload customer files, merge the feature branch, or deploy until the security matrix passes and the application has been tested against the local stack.

## Safety notes

- Never run `supabase link`, `supabase db push`, or any command targeting the connected cloud project as part of this local-only workflow.
- The current `supabase/config.toml` project ID does not match the connected Supabase project ID. Leave it unchanged for now; do not link or push until that mismatch is resolved deliberately.
- The cloud project's migration history is empty despite existing tables. Do not infer that it is a clean database.
- Client approval is a version-specific review record, not an electronic signature or legal acceptance.
