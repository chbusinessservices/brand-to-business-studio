# Asset 6 Completion — Contract Audit and Safe Build Plan

**Branch:** `feature/asset-6-completion`  
**Baseline:** `fix/asset-6-migration-chain`  
**Status:** design/audit artifact only; no database or application runtime changes in this commit.

## Purpose

Complete the CH Internal Workspace and Client Portal as two permissioned views over one delivery system. Keep organization identity shared, but do not assume the legacy `public.projects` table is a safe delivery-project contract. Client approvals are version-specific review records, not electronic signatures.

## Verified source facts on this branch

- The Asset 6 foundation migration is `20261204170000_client_delivery.sql`.
- It creates five delivery enums and delivery tables for milestones, tasks, input requests, files, file versions, review requests, approval decisions, billing links, internal notes, and audit events.
- It alters `public.organization_memberships` and `public.projects`, then creates indexes and policies against those shared tables.
- It creates or reuses the `ch-client-delivery` bucket with `ON CONFLICT (id) DO NOTHING`, and installs Storage policies.
- Membership creation is currently an existing-user workflow: `add_organization_member(p_organization_id, p_user_id, p_role)`. There is no email invitation lifecycle in this migration.
- The frontend performs browser-side upload steps: create file metadata, create version metadata, upload the object, then call `finalize_delivery_file_version`. The current path does not provide a complete compensating cleanup transaction if one of those steps fails.
- The frontend's client approval path calls `record_client_approval` and requires explicit acknowledgement that the decision is not an electronic signature.
- The migration contains a broad policy-removal loop for `organizations`, `organization_memberships`, `projects`, and `project_assignments`. It drops every policy found on those tables before installing the Asset 6 policies.
- The migration assumes existing columns and relations including `organizations(name, slug, is_ch_internal, created_by)`, `organization_memberships(organization_id, user_id, role)`, `projects(organization_id, status, created_at, created_by)`, and `project_assignments(project_id, user_id, role, assigned_by)`.

## Known compatibility blockers

The previous read-only production inventory reported that the hosted legacy `public.projects` table has `client_id`, `title`, and `slug`, and does not have `name` or `created_by`. It also reported that the delivery tables/enums and `ch-client-delivery` bucket were absent, the profiles table was absent, and the migration ledger could not be verified.

Those findings mean the existing foundation migration is **not approved for direct application**. In particular:

1. Its indexes, policies, triggers, and audit logic assume a project contract that is not present in the known hosted schema.
2. Dropping every policy from shared organization/project tables could remove protections used by other parts of the existing application.
3. `ON CONFLICT DO NOTHING` does not validate or repair an already-existing bucket's privacy, size, or MIME configuration.
4. Existing-user-ID membership insertion is not an invitation system and must not be presented as one.
5. The previous inventory flagged authorization-helper and legacy storage-policy concerns that must be rechecked against current definitions before relying on them.

## Required architecture decision

Use the existing organization and membership records as the shared tenant identity **only after their live definitions and constraints are re-inventoried**. Do not repurpose or mutate the legacy `public.projects` table for Asset 6.

The safe candidate is a delivery-owned project root (for example, `delivery_projects`) with a foreign key to the existing organization. All Asset 6 records—milestones, tasks, information requests, files, file versions, reviews, approvals, internal notes, billing links, and audit events—must reference that delivery project root. This isolates delivery lifecycle fields from the legacy project model while preserving the same client organization and user membership boundary.

Before adopting this candidate, verify:
- exact primary keys, unique constraints, role enum values, and RLS on organizations and memberships;
- whether an organization may have multiple legacy client/project records and how they map to a delivery engagement;
- the authoritative CH staff predicate and its execute grants;
- project-assignment semantics and whether assignments can be represented without assuming profile rows;
- Storage policy inventory, bucket configuration, and whether the legacy `client-vault` bucket must remain untouched.

## Authorization contract

| Actor | Workspace / delivery content | Client-facing material | Billing |
|---|---|---|---|
| CH internal staff | Full authorized management | Full authorized management | Manage |
| Contractor | Assigned project scope only | Only explicitly client-visible content | No access by default |
| Client owner/admin | No CH preparation or internal notes | Organization projects and client-facing content | View |
| Client contributor | Assigned project scope only | Assigned client-facing content and assigned actions | No access by default |
| Billing-only member | No projects, tasks, files, notes, or reviews | No delivery content | Billing links only |

Enforce this contract in database policies and narrow RPCs, not just conditional rendering. Any security-definer helper that accepts an actor UUID must bind the effective actor to `auth.uid()`; callers must not be able to supply another user's UUID to test or obtain access.

## Build sequence

1. **Inventory gate:** capture the live definitions of organizations, memberships, legacy projects, assignments, auth helpers, policies, storage buckets, storage policies, grants, and migration history. Read-only only.
2. **Schema boundary:** write an additive delivery schema using the verified organization/membership contract and a delivery-owned project root. Do not drop policies on shared legacy tables.
3. **RLS and RPCs:** implement and test the actor matrix above, including cross-organization denial, billing-only denial, contractor assignment scope, internal-note isolation, and exact-version approval.
4. **Storage lifecycle:** use a private bucket; validate path, MIME, byte size, ownership, and current-version sequence; make upload finalization recoverable and remove orphan metadata/objects through an authenticated, narrowly scoped cleanup path.
5. **Invitations:** create pending invitation records keyed to normalized email and organization/role; send invitations through a trusted server-side auth invitation flow; bind accepted identities to membership without trusting a client-supplied user ID.
6. **Application integration:** point both routes to the same delivery-owned project records and shared organization memberships. Keep internal-only notes and preparation data out of all client queries and signed-download paths.
7. **Billing boundary:** retain external payment links as links until a provider is selected. Provider webhooks and reconciliation must be server-side, authenticated, idempotent, and auditable; do not mark a link paid based on a browser callback.
8. **Verification:** regenerate Supabase types from the approved schema; run build, lint, unit, storage, workflow, and negative-access tests; complete the staging matrix before any production rollout.

## Explicit non-actions

- No production SQL, migration replay, schema-cache reload, Storage mutation, or deployment.
- No changes to `main` or the original `fix/asset-6-migration-chain` branch.
- No destructive changes to the legacy `projects`, organization, membership, or storage policies.
- No claim that build, lint, E2E, or security tests passed until they are executed in a real checkout and environment.
