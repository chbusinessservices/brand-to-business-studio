# Asset 6 — Staging Auth and Authorization Remediation Execution Record

**Date:** 2026-12-14  
**Scope:** Staging only  
**Supabase project:** `ch-business-services-asset-6-staging`  
**Project ref:** `ogetxcaxkkmpydoelrkw`  
**Repository:** `chbusinessservices/brand-to-business-studio`  
**Working branch:** `fix/staging-auth-remediation`  
**Base branch:** `fix/asset-6-migration-chain`  
**Base commit:** `a25d5fe20293716dc1312fe673255e7a5868460c`

## Status

- Staging database remediation migrations have been applied.
- Application and regression-test changes are committed on the working branch.
- GitHub Actions run `49292545086` completed successfully: remediation-file formatting, targeted ESLint, `bun run test`, and `bun run build` all passed. The build used non-secret placeholder Supabase variables and does not prove staging runtime connectivity.
- No pull request has been opened, no merge has occurred, and no deployment has occurred.
- Production Supabase, production Netlify, and `main` have not been modified.
- The final build, browser matrix, Netlify staging preview, and Auth password-protection setting remain unverified or blocked as described below.

## Database changes applied

### Platform identity and organization protection

- Authenticated users no longer have table-level UPDATE on `organizations`; column-level UPDATE is limited to `name` and `slug`.
- A database trigger rejects changes to `organizations.is_ch_internal` unless the authenticated actor has the canonical `user_roles.role = 'admin'` record.
- `set_organization_internal_status` is the explicit administrator operation and requires an audit reason.
- The trigger records the old/new internal-status values, actor, organization, and reason.
- Read-only inspection found no remaining Auth-user trigger that grants platform-admin role on confirmation or email update. The only Auth-user trigger is profile synchronization.

### Platform-admin lifecycle

- Added `grant_platform_admin(user_id, reason)` and `revoke_platform_admin(user_id, reason)`.
- Both require an existing platform administrator, use a transaction advisory lock, and write audit records.
- Grants require an active Auth user with a confirmed email.
- Revocation cannot remove the final platform administrator.
- Direct INSERT/UPDATE/DELETE on `user_roles` remains unavailable to authenticated users.
- The old `add_organization_member` RPC remains present for compatibility, but authenticated EXECUTE is revoked.

### Identity-bound organization invitations

- Added `organization_invitations` with a token hash, normalized email, role, creator, expiry, acceptance and revocation metadata.
- Invitation tokens are single-use, expire after seven days, and are not stored in plaintext.
- Acceptance requires a signed-in Auth user with a confirmed email matching the invitation.
- Acceptance rechecks that the invitation issuer still has authority for the role being granted.
- Added an explicit invitation-revocation operation with audit logging.
- Tenant owners can invite only approved client roles. Platform-admin authorization is required to issue an organization-owner invitation.
- Authenticated users have no direct table access to invitation records and cannot directly insert organization memberships.

### Project and delivery authorization

- `can_manage_project` now grants project-management authority only to verified CH internal staff.
- `is_project_client` recognizes members of non-internal organizations, including billing users and contractors, while excluding CH internal staff.
- Billing members can read their organization context and billing links but do not receive project access.
- Existing project assignment checks remain explicit; organization membership alone does not grant every project to contributors or contractors.
- The current `DeliveryApp` uses the newer `project_*` model. Legacy `tasks`, `files`, `review_requests`, and related tables were not dropped or migrated. `project_assignments_phase2` was not activated or granted access.
- Added an RLS-protected `profiles` directory, backfilled from existing Auth users, and synchronized on Auth email/metadata changes. Users can read their own/shared-organization profiles; CH internal staff can read profiles needed for project assignment.
- Added a restricted `clients` directory table and CH-staff-only list/create RPCs. Direct authenticated table access is revoked.
- Added delivery RPCs matching the current application contract for file-version registration/finalization, review requests, client task completion, client input, client approval, and billing links.
- Direct authenticated execution of the underlying action RPCs was revoked where the application now uses the scoped `delivery_*` wrappers.

## Application changes committed on the working branch

- Server route-access requests now attach the current Supabase bearer token in client middleware; server middleware independently verifies JWT claims and performs a fresh Auth identity lookup.
- Dashboard, internal workspace, and client portal routes use role-specific access checks.
- Sign-out and account changes clear protected query cache state.
- Added a verified invitation acceptance route.
- Replaced arbitrary user-ID membership assignment with invitation creation and acceptance.
- Added tenant-owner invitation UI for client roles and platform-admin owner-role selection.
- Updated DeliveryApp organization/project loading so CH internal staff can access all client organizations while tenant users remain scoped to their own organization.
- Added authorization regression tests and a branch-only GitHub Actions workflow. Targeted lint, tests, and build passed in workflow run `49292545086`.

## Verification performed against staging

All write tests below ran inside transactions and were rolled back unless explicitly noted.

- Direct authenticated update of `organizations.is_ch_internal` was denied.
- The platform-admin internal-status RPC successfully toggled a test organization in a transaction; the transaction was rolled back.
- Platform-admin grant/revoke round-trip succeeded in a transaction; the final-admin protection rejected revocation of the only administrator.
- An owner invitation created by the platform administrator was accepted by the matching confirmed synthetic identity in a transaction; the transaction was rolled back.
- An owner invitation issued by an administrator was rejected after that issuer's platform-admin authority was revoked inside a transaction.
- Invitation revocation completed successfully in a transaction.
- Client-directory create/list flow completed in a transaction and was rolled back.
- Client billing user can read one billing link and organization context but sees zero projects.
- Profile RLS test: a Client A user could read their own profile but not a Client B user's profile.
- Project-scope matrix:
  - CH owner: internal staff access across both client projects.
  - Client A admin: Client A project only.
  - Client A contributor: assigned Client A project only.
  - Client B admin: Client B project only.
  - Contractor: assigned Client A project only.
  - Client A billing: organization/billing access, no project access.
  - An unassigned synthetic JWT subject: no visible organizations or projects.
- Authenticated users have no direct INSERT/UPDATE on organization memberships, no direct DML on user_roles, no direct invitation-table access, no direct clients-table access, and no table-level organization UPDATE.
- Organization UPDATE column grants are limited to `name` and `slug`.
- No anonymous EXECUTE was found among the reviewed SECURITY DEFINER functions.

## Remaining blockers and required follow-through

1. **Leaked-password protection is still disabled.** The connected Supabase tools in this session do not expose an Auth configuration update action, so this setting was not changed. Supabase documents the feature under project Auth password settings and states it is available on Pro and above. Enable it in the staging project's Auth settings, then verify the setting and password lifecycle. See https://supabase.com/docs/guides/auth/password-security.
2. **Browser matrix is not complete.** The six existing staging identities are CH owner, Client A admin, Client A billing, Client A contributor, Client B admin, and Contractor. They do not match the planned six browser roles exactly (the planned Client A user, Client B user, and unauthorized Auth account are not present under those names). The unassigned JWT test is database-level only, not a browser session.
3. **Netlify staging context is unverified.** No Netlify connector/action is available in this session, and the Deploy Preview/Branch Deploy Supabase variables have not been proven to point exclusively at staging. No PR or deploy was created to avoid a preview accidentally using production credentials.
4. **Migration-history reconciliation is required before CLI deployment.** Staging contains four manually applied `staging_only_*` migrations that are not represented as matching migration files in this branch. Several earlier remote migration versions also differ from their repository filename versions. Do not run `supabase db push` until the remote/local history is reconciled.
5. **Browser verification remains pending.** No browser automation was run. The successful CI build used placeholder values and is not a staging runtime or Auth-session test.
6. **Linter findings remain.** Supabase reports the leaked-password warning, 28 RLS init-plan performance warnings, and 28 authenticated SECURITY DEFINER warnings. The SECURITY DEFINER functions retained for authenticated execution are intended policy helpers or scoped application operations with caller/tenant checks; no anonymous execution was found. The RLS performance warnings are not authorization bypasses and were left for a separate optimization pass. The repository-wide `bun run lint` was also attempted and failed on broad repo lint debt, including generated Supabase types and archived files; the scoped lint of remediation files passed in the successful CI run.

## Migration-history note

New staging migrations applied during this remediation:

- `20261214124102 staging_auth_platform_guardrails`
- `20261214124113 staging_auth_platform_guardrails_audit_reason_fix`
- `20261214124154 staging_identity_bound_organization_invitations`
- `20261214124559 staging_platform_admin_grant_revoke_audit`
- `20261214124656 staging_project_authorization_tightening`
- `20261214124943 staging_delivery_client_record_workflow`
- `20261214124950 staging_profile_directory_for_project_assignments`
- `20261214125010 staging_delivery_rpc_contract_alignment`
- `20261214125207 staging_invitation_revocation_and_actor_revalidation`
- `20261214125332 staging_delivery_rpc_privilege_narrowing`
- `20261214125517 staging_client_directory_internal_scope`
- `20261214125551 staging_client_directory_return_alias_fix`
- `20261214125744 staging_billing_member_organization_read`

The four existing staging-only manual migration entries are:
`staging_only_revoke_trigger_function_execute`,
`staging_only_narrow_anon_and_unused_table_grants`,
`staging_only_fix_add_organization_member_null_authorization`, and
`staging_only_normalize_can_manage_org_denial`.

**Release rule:** Keep this branch unmerged and undeployed until the staging-only Netlify context is verified, the migration history is reconciled, leaked-password protection is enabled, and the actual browser matrix plus build checks pass. Production remains out of scope.
