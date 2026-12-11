# Asset 6 — Deployment and integration runbook

## Branch and migration inventory

Implementation branch: `feature/asset-6-completion`  
Baseline branch: `fix/asset-6-migration-chain`

The reconciled implementation is authored as five additive stages:

1. `20261211010000_asset6_delivery_schema_stage_a.sql`
2. `20261211020000_asset6_delivery_authorization_stage_b.sql`
3. `20261211030000_asset6_delivery_file_lifecycle_stage_c.sql`
4. `20261211040000_asset6_delivery_invitations_stage_d.sql`
5. `20261211050000_asset6_billing_reconciliation_stage_e.sql`

**Do not run `supabase db push` or replay the historical migrations yet.** The branch still contains the original 20261118 and 20261204 migration files. A fresh read-only Supabase migration listing returned an empty `migrations` array even though the production database already contains the legacy public schema and policies. Treat the schema as manually provisioned/untracked until proven otherwise. A normal Supabase migration run may attempt to replay the historical files before Stage A. The release operator must first compare the exact hosted migration ledger with every repository migration and establish a reviewed reconciliation plan. Do not mark migrations applied or repair migration history by guesswork.

The Stage A–E files have not been executed against local, staging, or production Supabase. Their SQL still requires execution against an isolated restore of the current production schema, followed by review of the query plans, constraints, effective policies, and runtime behavior.

## Fresh read-only production findings

The latest read-only inventory against project `psesntkpypaqetossebl` confirmed:

- `public.projects`, `clients`, `profiles`, `client_memberships`, `organization_memberships`, and `project_assignments` exist.
- `projects` requires `client_id`, `title`, and unique `slug`; it has nullable `organization_id`, `name`, and `created_by`, and uses the legacy `project_status` enum. It has canonical `target_completion_date` and `handoff_notes`.
- `clients.email` is required. The Workspace client-record form therefore requires an email and uses a CH-authorized RPC instead of relying on the legacy `clients` table policy.
- `profiles.id` references `auth.users.id`; the production profile table currently has zero rows. The invitation RPC now bootstraps the inviter/invitee profile from the authenticated user's email before creating profile-backed assignments.
- Unique indexes exist for `organization_memberships(organization_id,user_id)`, `client_memberships(client_id,user_id)`, and `project_assignments(project_id,user_id)`; the invitation acceptance upserts target those verified keys.
- The production `projects_scoped_read` policy contains an organization-wide client-membership condition. Asset 6 avoids that legacy read path by listing projects through the new exact-client/assignment-scoped RPC; the legacy policy itself is not changed.
- The `clients` table's existing full-access policy uses `is_admin_or_owner()`, not the CH staff helper. Asset 6 uses dedicated CH-staff RPCs to list and create client records instead of assuming that legacy policy grants the intended access.
- Storage currently has a private `client-vault` bucket with no size/MIME restrictions; `ch-client-delivery` is absent. Stage C creates a separate private bucket with a 25 MB allowlist and leaves `client-vault` unchanged.
- Production currently reports zero rows in clients, projects, profiles, assignments, and most legacy delivery tables; the organizations and organization-membership tables contain existing rows. Do not treat this as authorization test coverage.

These are read-only metadata/schema observations. No production data or schema was changed.

## Required Edge Function secrets

Supabase provides the project URL and project API keys to Edge Functions. Verify those environment variables are present in the target project. Configure:

| Secret | Used by |
|---|---|
| `RESEND_API_KEY` | `delivery-invite` |
| `DELIVERY_INVITE_FROM` | `delivery-invite`, verified sender address |
| `SITE_URL` | invitation redirect and Stripe return URLs |
| `DELIVERY_ALLOWED_ORIGIN` | invitation and checkout CORS allowlist |
| `STRIPE_SECRET_KEY` | `delivery-create-checkout` |
| `STRIPE_WEBHOOK_SECRET` | `delivery-stripe-webhook` |

Do not place service-role or Stripe secrets in Vite environment variables or browser code.

## Edge Functions

Deploy only after the reconciled migrations are applied and tested in staging:

- `delivery-invite`: authenticated CH staff call; creates a one-time email-bound invitation, generates a Supabase Auth invite or magic link, and sends it through Resend.
- `delivery-download`: authenticated caller; reads file-version metadata under the caller's RLS context, then uses the service role to issue a 60-second signed URL. Direct authenticated reads from the delivery Storage bucket are not granted.
- `delivery-create-checkout`: authenticated CH staff call; creates a billing draft and Stripe Checkout Session, then binds the returned URL and session ID to the billing record.
- `delivery-stripe-webhook`: public webhook endpoint; verifies Stripe's HMAC signature and timestamp before sending an idempotent event to the service-role reconciliation RPC.

The webhook function has `verify_jwt = false` in `supabase/config.toml`; the Stripe signature check is its authentication boundary. Keep all other functions JWT-protected.

Configure Stripe to send these events to:
`https://<project-ref>.supabase.co/functions/v1/delivery-stripe-webhook`

- `checkout.session.completed`
- `checkout.session.async_payment_succeeded`
- `checkout.session.expired`

Refunds, disputes, subscriptions, tax, receipts, and payout reconciliation are not included in this initial adapter.

## Application setup

- Confirm the deployed application serves `/workspace`, `/portal`, and the authenticated `/invite/accept` route.
- Configure Supabase Auth Site URL and allowed redirect URLs for the production and staging domains.
- Configure Resend's sender domain and verify delivery to both new and existing Supabase users.
- Confirm Stripe Checkout success and cancel URLs point to the deployed Client Portal.
- Keep external/manual payment URLs supported while Stripe is configured.

## Local/staging verification sequence

Do not start with the live production project.

1. Restore the current production schema into an isolated Supabase staging project, including the legacy objects and policies described in the reconciliation specification.
2. Resolve migration history without replaying the old Asset 6 migrations. Review the final migration plan before any application.
3. Apply Stage A–E to the isolated restore and resolve all SQL/runtime failures there.
4. Regenerate the Supabase TypeScript definitions from the isolated applied schema:
   `supabase gen types typescript --local > src/integrations/supabase/types.ts`
5. Run `npm run build`, `npm run lint`, `npm run test:delivery`, and `npm run test:delivery:storage` in the repository checkout.
6. Run the full actor and negative-access matrix in `docs/asset-6-security-test-matrix.md`.
7. Deploy Edge Functions to staging, configure the secrets above, and run invite, upload, checkout, webhook, and retry tests.
8. Capture CI logs, test fixtures, and security results before asking for production authorization.

The existing repository checkout was not available in the execution environment for this implementation pass. Therefore no local build, lint, type generation, or E2E result is claimed here.

## Explicit non-actions

- No production SQL, migration replay, schema-cache reload, Storage mutation, or deployment.
- No edits to `main` or `fix/asset-6-migration-chain`.
- No migration-history repair or fake applied-migration records.
- No production test data, invitations, customer files, or payment events created.
