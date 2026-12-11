# Asset 6 Completion — Production Contract Reconciliation

**Branch:** `feature/asset-6-completion`  
**Baseline:** `fix/asset-6-migration-chain`  
**Evidence:** prior uploaded production schema snapshot and CH Asset 6 reconciliation specification in the Library.  
**Status:** implementation artifacts authored on the isolated branch. Nothing has been applied to a database or deployed. Build, lint, type generation, and end-to-end tests remain unverified.

## Corrected production baseline

The production schema snapshot is a schema dump, not a row-data dump. It establishes object definitions, but does not establish row counts, profile-to-auth ID equality, current bucket rows/settings, or existing Storage objects.

Verified production objects include:
- `organizations`, `organization_memberships`, `clients`, `client_memberships`, `profiles`, `projects`, `project_assignments`, `project_assignments_phase2`;
- legacy `milestones`, `tasks`, `file_versions`, `review_requests`, `approval_decisions`, `internal_notes`, and `audit_events`;
- existing `org_role`, `item_visibility`, `approval_status`, `project_status`, `task_status`, and other legacy enum types.

The live Supabase inventory also confirms the delivery-specific tables/enums are absent. A fresh migration listing returned an empty migration ledger, despite the existing schema objects; treat this as manually provisioned/untracked schema until reconciled. The live inventory confirms unique membership/assignment indexes, a required `clients.email`, zero `profiles` rows, and only the private legacy `client-vault` bucket.

## Confirmed contracts that Asset 6 must respect

### Organizations, clients, and memberships

- `organizations` already has `id`, `name`, `slug`, `is_ch_internal`, `created_by`, and `created_at`.
- `organization_memberships` has `organization_id`, `user_id`, and `role`, with a unique `(organization_id, user_id)` constraint. `invited_by` is absent and may be considered only as a reviewed additive column.
- `clients` already exists and has nullable `organization_id`.
- `client_memberships` already exists and is part of the client access boundary. Client access must be scoped through the actual `projects.client_id` / `clients.organization_id` / `client_memberships.client_id` relationship—not merely organization membership.

### Projects

Production `public.projects` includes:
- required `client_id`, `title`, and unique `slug`;
- `status public.project_status`;
- `start_date`, canonical `target_completion_date`, `organization_id`;
- `objective`, `scope_summary`, `exclusions`, `active_pillars`;
- canonical `handoff_notes`, plus `name` and `created_by`.

Preserve the required `client_id`, unique slug, and existing foreign-key delete behavior. Do not add duplicate `target_date` or `handoff_summary`; use `target_completion_date` and `handoff_notes`. Keep the legacy `project_status` distinct from any new delivery lifecycle enum.

Asset 6 should add its own delivery tables (such as `project_milestones`, `project_tasks`, `project_files`, and related records) referencing the verified existing `public.projects` root. Do not invent a parallel `delivery_projects` root and do not merge delivery tables with legacy `milestones`, `tasks`, `file_versions`, or other legacy records.

### Profiles and assignments

- `profiles` exists and is keyed by `id`; its `id` references `auth.users(id)`.
- Legacy `project_assignments.user_id` and `assigned_by` reference `profiles(id)`, not directly `auth.users(id)`. The table also has role and permission flags that must be preserved.
- `project_assignments_phase2` is a separate table whose `user_id` references `auth.users(id)`. It has RLS enabled and no policy in the schema snapshot.
- Do not merge the two assignment tables. Do not compare profile IDs directly to `auth.uid()` unless the identity mapping has been verified. Translate through `profiles` or another explicitly verified relationship.

### Legacy files, approvals, notes, audit, and Storage

- Legacy `file_versions` has `project_id` and no `file_id`; its existing `invalidate_prior_approvals()` trigger/function uses `NEW.project_id` and `NEW.id`.
- Legacy `review_requests`, `approval_decisions`, `internal_notes`, and `audit_events` must remain separate from the Asset 6 delivery tables.
- Preserve the legacy `trg_invalidate_prior_approvals` and `trg_auto_audit_internal_notes` contracts.
- Existing Storage policies are scoped to `client-vault`; preserve them and do not change the legacy bucket behavior.
- The schema snapshot does not contain bucket rows, so it cannot prove whether `ch-client-delivery` exists or its current settings. Check the bucket row and configuration separately before any bucket operation.

## Confirmed migration hazards

The six source migrations on the Asset 6 branch are:
1. `20261118000001_0ch_studio_os_schema.sql`
2. `20261204170000_client_delivery.sql`
3. `20261204180000_finalize_delivery_file_version.sql`
4. `20261204190000_fix_finalize_delivery_file_version.sql`
5. `20261204200000_fix_delivery_storage_upload_policy.sql`
6. `20261207190000_fix_delivery_storage_content_length.sql`

Do not replay these historical migrations as a production chain.

Specific blockers:
- The baseline migration redefines legacy `invalidate_prior_approvals()` around a `NEW.file_id` shape that production `file_versions` does not have.
- The Asset 6 foundation migration contains a blanket policy-drop loop for `organizations`, `organization_memberships`, `projects`, and `project_assignments`. Production has existing policies on these tables; permissive policies combine with OR, so the complete effective policy set must be reconciled without deleting the legacy set.
- Existing policy names include `org_ch_staff_write` and `projects_ch_staff_write`; plain duplicate `CREATE POLICY` statements will fail.
- The Asset 6 helpers and assignment trigger treat `project_assignments.user_id` as an auth user ID and do not fully scope clients by `projects.client_id` and `client_memberships`.
- The baseline migration adds duplicate project fields `target_date` and `handoff_summary` instead of using the canonical production fields.
- `ON CONFLICT DO NOTHING` for the bucket does not validate the settings of a pre-existing bucket.
- New tables may inherit broad default privileges in this project; explicitly revoke inherited access and grant only the reviewed minimum.

Only the final corrected file-version finalization and Storage behavior should be carried into a new reconciled migration. Do not retain superseded intermediate function bodies.

## Required authorization model

| Actor | Project delivery scope | Internal notes | Billing |
|---|---|---|---|
| CH staff | Full authorized delivery scope | Read/write | Manage |
| Contractor | Assigned project scope only | No access | No access by default |
| Client owner/admin | Client's own projects and client-facing content | No access | View |
| Client contributor | Assigned client project scope and client-facing actions | No access | No access by default |
| Billing-only member | No delivery content | No access | Billing-only |
| Unassigned, unrelated, anonymous | No access | No access | No access |

Enforce the model in RLS and narrowly scoped RPCs. Validate project-to-client and client-to-membership relationships for every client-facing read or write. Client approval must bind to one exact file version and retain the acknowledgement that it is a review record, not an e-signature.

## Current branch implementation

The first isolated schema increment is now authored at
`supabase/migrations/20261211010000_asset6_delivery_schema_stage_a.sql`.

It adds a one-to-one `project_delivery_state` record plus the delivery milestones,
tasks, input requests, files, versions, reviews, approvals, billing links,
internal notes, and audit tables. It adds the five delivery-specific enums and
delivery-only indexes. Its preflight checks the reviewed project/client/
organization/client-membership/profile/auth relationships and aborts if the
target delivery objects already exist or a same-named enum has different labels.

Stage A deliberately:
- does not alter `projects`, `clients`, `organizations`, memberships,
  profiles, either assignment table, or any legacy table;
- does not drop or create policies on shared legacy tables;
- does not redefine legacy functions or triggers;
- does not create or modify any Storage bucket or policy;
- enables RLS and revokes authenticated/anonymous access on the new tables,
  granting table access only to `service_role` until Stage B is reviewed.

This is a branch artifact only. It has not been applied to any database and has
not been executed against a local or staging Supabase instance. It is not yet a
complete functioning Workspace/Portal backend.

## Current implementation added on the isolated branch

- **Stage A schema:** delivery lifecycle state, milestones, tasks, input requests, files, versions, reviews, approvals, billing links, internal notes, and audit records. It references the existing `public.projects` root and adds same-project constraints for milestones, tasks, files, versions, and review requests.
- **Stage B authorization:** auth.uid()-derived CH staff, client-admin, project-assignment, client-contributor, and billing-only helpers; RLS policies for delivery tables; exact-client project listing RPC; narrow client task, input-response, and approval RPCs. Existing legacy shared-table policies are not changed.
- **Stage C files:** private delivery bucket preflight, delivery-only Storage insert/delete policies, server-created version paths, server-side finalization and version supersession, discard/cleanup RPC, and a 60-second RLS-gated signed-download Edge Function. Direct authenticated Storage reads are not granted.
- **Stage D invitations:** pending email invitations with hashed one-time tokens, expiry/revocation, email binding, idempotent acceptance, role-conflict protection, and project assignment creation. The Edge Function uses Supabase Auth-generated links and Resend.
- **Stage E billing:** optional Stripe checkout creation, signed webhook verification, provider event idempotency, amount/currency/reference matching, and server-side paid/expired status reconciliation.
- **Workspace/Portal integration:** exact-client project listing RPC, project state initialization and status, CH-authorized client record listing/creation RPCs (rather than relying on the legacy `clients` policy), email invitation controls, scoped client responses and approvals, client-action completion, CH-only internal notes, server-generated file-version paths, upload cleanup, 60-second RLS-gated signed downloads, and Stripe checkout creation UI.
- **Invitation acceptance route:** authenticated `/invite/accept` route registered in the generated TanStack route tree.
- **Verification documentation:** updated actor matrix and deployment/configuration runbook.

These are authored source changes, not verified runtime behavior. The live production inventory is read-only and did not modify any production objects or data. The Stripe adapter currently does not implement refunds, disputes, subscriptions, tax, receipts, or payout reconciliation. Client and contractor uploads are not enabled; CH staff uploads are the only supported delivery upload path.

## Safe completion sequence

1. **Preflight inventory:** verify current table/column/constraint/index definitions, effective policies, function owners/signatures/grants, triggers, default privileges, and Storage bucket rows/settings. Separately capture row counts and NULL/identity checks in an isolated restore or explicitly authorized read-only data capture.
2. **Preserve legacy:** do not alter shared tables, policies, functions, triggers, assignments, or `client-vault` behavior in the initial delivery-schema stage.
3. **Add delivery objects:** preflight each enum/table/index before creation. Create the delivery-specific tables referencing existing `public.projects`; keep legacy tables distinct. Explicitly revoke inherited grants and enable deny-by-default RLS.
4. **Authorization:** implement delivery-only helpers that resolve actor identity correctly through `profiles` where required and scope client access by the exact client record and membership. Never accept a caller-supplied actor UUID as authority.
5. **Storage:** verify the actual bucket before creating or changing it. Preserve `client-vault`. Add delivery Storage policies only after helper tests; validate object path, version registration, MIME, byte size, ownership, and finalization.
6. **Application:** connect Workspace and Portal to the same delivery tables and verified organization/client relationships. Internal notes and owner-preparation content must not enter client queries or signed-download paths.
7. **Invitations:** implement a pending email invitation lifecycle with trusted server-side auth invitation, expiry/acceptance, and membership binding. Do not treat an existing-user UUID insertion as an email invitation.
8. **Billing:** retain payment links until a provider is selected. Provider webhooks/reconciliation must be server-side, authenticated, idempotent, and auditable.
9. **Verification:** regenerate Supabase types; run build, lint, unit, storage, workflow, and negative-access tests; complete the staging security matrix before requesting any production rollout.

## Non-actions

- No production SQL, migration replay, schema-cache reload, Storage mutation, or deployment.
- No edits to `main` or the original `fix/asset-6-migration-chain` branch.
- No dropping/replacing existing policies or legacy functions/triggers.
- No merging of legacy and delivery tables or the two assignment tables.
- No claim that build, lint, E2E, or security tests passed until run in a real checkout and environment.
