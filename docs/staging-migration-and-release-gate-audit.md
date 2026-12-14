# Staging migration and release-gate audit

**Scope:** staging project `ogetxcaxkkmpydoelrkw` and branch `fix/staging-auth-remediation` only.  
**Audit type:** read-only comparison; no migration repair, database mutation, Netlify change, PR, or deployment was performed.

## Migration ledger comparison

The staging Supabase migration ledger contains 26 entries. The branch's `supabase/migrations` directory contains 20 SQL files. These are not yet a CLI-reproducible one-to-one chain.

### Remote ledger entries

| Remote version | Remote name | Repository state |
|---|---|---|
| 20261212050539 | 0000_inquiry_baseline | SQL exists as `drizzle/migrations/0000_migration.sql`, not under Supabase migration path |
| 20261212050541 | 0001_harden_inquiry_and_role_grants | SQL exists as `drizzle/migrations/0001_harden_inquiry_and_role_grants.sql`, not under Supabase migration path |
| 20261212050542 | 0002_has_role_caller_only | SQL exists as `drizzle/migrations/0002_has_role_caller_only.sql`, not under Supabase migration path |
| 20261212050544 | 20261118000001_ch_studio_os_schema | Matching SQL exists as `20261118000001_0ch_studio_os_schema.sql`; filename version differs and basename has a leading `0` typo |
| 20261212050546 | 20261204170000_client_delivery | Matching SQL exists; filename version differs |
| 20261212050547 | 20261204180000_finalize_delivery_file_version | Matching SQL exists; filename version differs |
| 20261212050549 | 20261204190000_fix_finalize_delivery_file_version | Matching SQL exists; filename version differs |
| 20261212050551 | 20261204200000_fix_delivery_storage_upload_policy | Matching SQL exists; filename version differs |
| 20261212050552 | 20261207190000_fix_delivery_storage_content_length | Matching SQL exists; filename version differs |
| 20261212050642 | staging_only_revoke_trigger_function_execute | Applied remotely; no matching SQL file found |
| 20261212050718 | staging_only_narrow_anon_and_unused_table_grants | Applied remotely; no matching SQL file found |
| 20261212050833 | staging_only_fix_add_organization_member_null_authorization | Applied remotely; no matching SQL file found |
| 20261212050927 | staging_only_normalize_can_manage_org_denial | Applied remotely; no matching SQL file found |
| 20261214124102–20261214125744 | 13 staging auth/delivery remediation migrations | Matching timestamped SQL files exist in this branch |

### Additional repository migration

`supabase/migrations/20261210230000_delivery_client_record_workflow.sql` is present in the branch but has no matching entry in the staging ledger. Its SQL is materially the same client-record workflow later applied as remote migration `20261214124943_staging_delivery_client_record_workflow`. It is a duplicate/unapplied local migration candidate and must not be run against staging without explicit reconciliation.

## Why migration repair was not run

- The first nine remote ledger entries use MCP-generated remote version timestamps that differ from several repository filename timestamps.
- Three historical SQL migrations are present in Drizzle's migration directory but not in Supabase's canonical migration directory.
- Four staging-only migration entries have no source SQL in the repository.
- One additional repository SQL migration has no corresponding remote ledger entry and duplicates a later applied migration.
- The exact historical SQL for the four staging-only entries has not been recovered. Replacing them with empty/no-op files or guessing their contents would make a fresh environment non-reproducible.
- Directly editing `supabase_migrations.schema_migrations`, blindly using migration repair, or running `db push` could falsely mark schema changes as applied or replay changes. None was attempted.

**Current conclusion:** staging schema state is present, but the repository-to-staging migration chain is not yet reconciled. The safe next step is to recover/authoritatively reconstruct the four staging-only SQL files, map all remote versions to canonical Supabase migration files, remove or supersede the duplicate unapplied migration, then verify the chain against a disposable local database before any remote migration-history repair.

## Netlify staging-only environment verification

- The branch's `netlify.toml` specifies `bun run build`, `dist`, Node `22.12.0`, and the Netlify Nitro preset. It contains no environment-specific Supabase project binding.
- No Netlify connector/action is available in the connected tools or plugin search results in this session.
- GitHub's connected read API does not expose repository Actions secrets or their values. No Netlify API token or site ID is available in this workspace.
- Therefore the Netlify site ID, deploy-context variables, branch-deploy settings, Deploy Preview variables, and runtime Supabase project ref could not be verified.
- No pull request was opened because it could trigger a Netlify Deploy Preview with an unverified backend configuration.
- No staging build was published.

## Browser matrix readiness

Read-only staging Auth inspection found six confirmed synthetic `example.test` identities:

- `asset6-owner@example.test` — CH owner
- `asset6-client-a-admin@example.test` — Client A admin
- `asset6-client-a-billing@example.test` — Client A billing
- `asset6-client-a-contributor@example.test` — Client A contributor
- `asset6-client-b-admin@example.test` — Client B admin
- `asset6-contractor@example.test` — contractor

The planned unauthorized/no-membership browser identity is not among those six. Passwords or browser sign-in credentials are not available to this session. No actual browser sessions or browser matrix were run.

## Release blockers

1. Recover or reconstruct the four staging-only historical migration SQLs and create a reproducible canonical migration chain.
2. Reconcile the unmatched migration filename versions without replaying schema changes.
3. Obtain authorized read access to the Netlify site/deploy settings or connect a Netlify integration; verify Deploy Preview and branch deploy variables resolve exclusively to `https://ogetxcaxkkmpydoelrkw.supabase.co` and the matching staging publishable key.
4. Provision a disposable unauthorized synthetic Auth identity and secure test credentials for the six role identities, preferably as CI secrets rather than chat messages.
5. Run the real browser matrix against a verified staging-only preview, including cross-tenant direct navigation and server actions.
6. Only after those gates pass, publish the staging build.

**Production:** not queried or modified as part of this audit.


## Accepted staging security exception: leaked-password screening

**Decision date:** 2026-12-14  
**Environment:** staging project `ogetxcaxkkmpydoelrkw` only  
**Decision:** retain the current Supabase plan and document the limitation as an accepted security exception; do not upgrade the project solely to enable this feature at this time.

### Finding

The staging project's Supabase Auth configuration rejected the attempt to enable **Prevent the use of leaked passwords** with the following plan restriction:

> Configuring leaked password protection via HaveIBeenPwned.org is available on Pro Plans and up.

Accordingly, HaveIBeenPwned.org leaked-password screening is **not enabled** and must not be represented as active. This is a plan entitlement limitation, not evidence that the setting was successfully saved.

### Risk and compensating controls

Without breached-password screening, users may choose passwords previously exposed in known data breaches. Password strength requirements, email verification, MFA where supported and enabled, login rate limiting, and suspicious-authentication monitoring can reduce related risk, but they are not equivalent to checking passwords against HaveIBeenPwned.org.

The existence and effective configuration of those compensating controls have not been established by this exception record. They must be independently verified before being described as implemented.

### Scope, acceptance, and review

- The project owner elected to keep the current plan and accept/document this specific staging limitation rather than upgrade.
- This acceptance applies only to the staging project's leaked-password screening setting. It does not waive other identity, authorization, tenant-isolation, migration, or release requirements.
- Reassess if the project plan changes, the feature becomes available under the current plan, authentication risk changes materially, or before production launch.
- Before any production use, obtain a separate risk decision for production; this staging exception does not authorize or imply a production exception.
- No Supabase Auth configuration was changed by this documentation update. No migration, build, or deployment was run.

**Release-gate treatment:** record leaked-password screening as an accepted staging exception, not a passed technical control. All other release gates remain independently applicable.
