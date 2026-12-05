# CH Business Services — Supabase migration guide

## Canonical migration order

The active migration chain is intentionally limited to timestamped schema changes:

1. `20261118000001_0ch_studio_os_schema.sql` — CH Studio OS foundation, organizations, memberships, projects, assignments, legacy work tables, and baseline RLS.
2. `20261204170000_client_delivery.sql` — extends the existing foundation with Asset 6 delivery tables, scoped permissions, private Storage bucket, and approval RPCs.
3. `20261204180000_finalize_delivery_file_version.sql` — adds upload finalization validation.
4. `20261204190000_fix_finalize_delivery_file_version.sql` — aligns finalization with the version-registration trigger.
5. `20261204200000_fix_delivery_storage_upload_policy.sql` — aligns Storage upload authorization with the registered current version.

The old `20261118000002_bootstrap_org_and_test_users.sql`, `20261118_ch_studio_os_additions.sql`, and `00_TEST_ISOLATION_VERIFICATION.sql` were retired from the active migration directory. They duplicated the schema, assumed an unrelated Lovable schema, or attempted direct inserts into `auth.users`. Do not restore or execute them.

## Local development

Use the local Supabase stack and the CLI from the repository root. CLI v3 database commands target the local stack unless `--remote` is explicitly supplied.

```bash
npx --yes supabase@3.5.0 start
npx --yes supabase@3.5.0 migration list
npx --yes supabase@3.5.0 migration up
npx --yes supabase@3.5.0 migration list
```

The first `migration up` initializes the local migration-history table and applies pending migrations in order. A missing `supabase_migrations.schema_migrations` table before the first migration run is expected; do not create it manually.

Do not use `db reset` for this repair workflow. It is destructive to local database contents.

## Test identities and fixtures

Never create users by inserting directly into `auth.users`. Supabase Auth owns that schema. The local integration scripts create synthetic users through the Supabase Auth Admin API using the local service-role key:

```bash
npm run test:delivery
npm run test:delivery:storage
```

Both scripts require local-only values from `supabase status -o env` and enforce an exact `localhost` or `127.0.0.1` API hostname. Set `LOCAL_TEST_PASSWORD` to a disposable password of at least 12 characters. Never provide hosted keys or a hosted project URL.

The tests create synthetic users, organizations, projects, memberships, assignments, file metadata, and Storage objects. They do not automatically delete the fixtures; use a disposable local database.

## Production safeguards

- Do not link this local repository to the hosted project as part of local testing.
- Do not run `db push --remote`, `migration repair --remote`, or hosted SQL.
- The hosted project has pre-existing tables and no matching migration history; it requires a separate schema inventory and baseline plan before any deployment.
- Do not upload real client documents or invite clients until local migration, security, application, and staging gates pass.
