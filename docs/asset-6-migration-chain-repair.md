# Asset 6 migration-chain repair

## Why the migration chain changed

The previous migration directory contained three competing setup paths:

- The timestamped CH Studio OS foundation already created `organizations`, `organization_memberships`, `projects`, and `project_assignments`.
- The legacy additions file attempted to alter a separate pre-existing Lovable schema and repeated the organization/RLS setup.
- The bootstrap and SQL verification files inserted directly into `auth.users`, used a nonexistent `aud_role` column and placeholder password hashes, and contained malformed fixture SQL.

The Asset 6 migration also attempted to create the four foundation tables again and referred to `public.org_member_role`, `public.app_role`, and `public.has_role`, which are not defined by the timestamped CH foundation migration.

The repaired Asset 6 migration now extends the existing CH foundation tables, uses the existing `public.org_role` enum, and provides the delivery-specific tables separately. Legacy policies on the four shared foundation tables are removed before the Asset 6 policy set is created, because permissive PostgreSQL policies combine with OR.

## Security and integrity corrections

- CH internal staff checks require membership in the actual CH internal organization; membership in an unrelated organization no longer qualifies.
- The legacy scoped-access helpers reject attempts to query access for a different user ID.
- Internal-note and approval-decision foreign keys use `ON DELETE RESTRICT` with their `NOT NULL` columns.
- Legacy approval invalidation finds prior versions through `file_versions.file_id`; it no longer references a nonexistent `NEW.project_id` on the file-version trigger row.
- Organization and project authorization is based on the CH membership model. Billing-only memberships cannot read organization or project records.
- The billing-only RPC returns only billing-link fields (`id`, `label`, `url`, `status`), not project IDs or project names.
- Project assignment roles are synchronized from the assignee's organization membership by a trigger. The client UI does not supply or elevate this role.
- CH internal staff and properly assigned contractors are authorized for delivery uploads and finalization through the same project-scope checks.

## Local test gates

After pulling the repair branch into the intended local repository:

1. Inspect `supabase/migrations` and confirm only the canonical timestamped SQL files are active.
2. Start local Supabase.
3. Run `supabase migration up` against the local stack.
4. Run `npm run test:delivery` for tenant isolation and role boundaries.
5. Run `npm run test:delivery:storage` for private Storage, version registration, finalization, and version-specific approvals.
6. Run `npm run lint`, `npm test`, and `npm run build`.

The local test scripts use Supabase Auth Admin API for synthetic identities; no SQL migration inserts into `auth.users`.

## Not yet verified

The GitHub repair branch has not been executed against the user's local Docker database. SQL application, Storage behavior, frontend lint/tests/build, and the full integration suites remain release gates. Do not treat Asset 6 as client-ready until the user reports successful local results and a separate staging review is completed.

The hosted Supabase project is deliberately untouched. Its existing tables and empty migration history require an independent schema inventory and migration-baseline plan before any production deployment.
