# CH Business Services — Supabase migration guide

## Canonical migration order

The active migration chain is intentionally limited to timestamped schema changes:

1. `20261118000001_0ch_studio_os_schema.sql` — CH Studio OS foundation, organizations, memberships, projects, assignments, legacy work tables, and baseline RLS.
2. `20261204170000_client_delivery.sql` — extends the existing foundation with Asset 6 delivery tables, scoped permissions, private Storage bucket, and approval RPCs.
3. `20261204180000_finalize_delivery_file_version.sql` — adds upload finalization validation.
4. `20261204190000_fix_finalize_delivery_file_version.sql` — aligns finalization with the version-registration trigger.
5. `20261204200000_fix_delivery_storage_upload_policy.sql` — aligns Storage upload authorization with the registered current version.
6. `20261207190000_fix_delivery_storage_content_length.sql` — validates allowed MIME types and upload size in the private Storage policy.

The active local directory therefore contains four migrations after `20261204170000_client_delivery.sql`, including the later Storage content-length policy fix. Keep all active timestamped migrations in order when validating the local chain.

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
- Do not run `db push`, migration repair, a migration replay, or manual SQL/function creation against the hosted project. In particular, do not apply `20261204170000_client_delivery.sql` directly to production.
- The hosted project has pre-existing tables and no matching migration history. An empty migration history does not prove that none of the migration objects already exist.
- Begin with a read-only inventory of hosted tables and columns, enums, functions, triggers, policies, grants, Storage buckets, and migration history. Do not make production changes during inventory.
- Compare the inventory with every migration in the canonical local chain. Classify objects as missing, matching, or different, and identify effects on existing workflows and security boundaries before designing changes.
- Prepare a production-specific baseline and additive reconciliation plan. Separate genuinely missing objects from existing objects that need reconciliation, and preserve legacy workflows and policies unless a reviewed change explicitly requires otherwise.
- Review and validate the production-specific plan before authorizing deployment. Do not treat the local migration chain as a production replay plan.
- `public.create_client_organization` must retain its CH staff authorization check: reject when `auth.uid()` is null or `public.is_ch_internal_staff(auth.uid())` is false. Do not weaken this check or grant broader access to resolve the frontend error.
- Do not upload real client documents or invite clients until local migration, security, application, and staging gates pass.
