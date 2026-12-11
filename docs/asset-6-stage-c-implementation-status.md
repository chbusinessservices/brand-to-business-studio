# Asset 6 — Stage C implementation status

**Branch:** `feat/asset-6-stage-c-remediation`  
**Base:** `fix/asset-6-migration-chain`  
**Disposition:** frontend remediation committed; database remediation blocked pending a safe migration-chain design.  
**Execution boundary:** no SQL was executed; no Supabase project or database was accessed or changed. Repository event discovered during final verification: PR [#26](https://github.com/chbusinessservices/brand-to-business-studio/pull/26) was merged into `main` at `2026-12-11T02:46:14Z` by the GitHub account `chbusinessservices`. This assistant did not invoke a PR-creation or merge action. The merged PR recorded head `ea4a1012315e5ccea0318977ab6c925874033f61`; subsequent Stage C branch commits are not part of that merge. A Netlify deployment triggered by the main-branch update has not been verified.

## Implemented on this branch

### Delivery application

- Added an authoritative `is_ch_internal_staff(uid)` status query and removed the dangling `adminAccess` reference.
- Restricted internal-notes queries and the notes panel to verified CH staff.
- Restricted delivery-audit queries and the audit panel to verified CH staff.
- Switched client input, client task completion, approval, and billing calls to the Stage B `delivery_*` RPC contract.
- Replaced direct review-request insertion with `delivery_create_review_request`.
- Replaced direct `project_file_versions` insertion and legacy finalization calls with the registration/upload/finalization RPC flow.
- Kept Storage `upsert: false`. If an upload response is lost, the client checks the existing object and accepts it only when its bytes exactly match the selected file; it then invokes finalization for the same registered version.
- Added a pending first-file record state so a failed initial upload can be retried against the same file record instead of creating duplicate file records.
- Prevented signed URLs for versions without `uploaded_at`.
- Restricted contractor upload affordances to `client_review` files.
- Replaced free-text assignment UUID entry with an organization-membership/profile selector, using `profiles.id` as the assignment foreign key.

### Static contract guard

Added `scripts/check-stage-c-delivery-contract.mjs` and the `npm run test:delivery:contracts` script. It checks that the UI uses the narrow RPC names, gates notes/audit by CH staff, preserves no-overwrite upload behavior, and does not regress to direct version/review writes or free-text assignment IDs.

## Database implementation blocker — intentionally not changed

The current historical migration chain cannot be safely made executable under the approved preservation boundary by simply appending another migration:

1. `20261204170000_client_delivery.sql` contains a dynamic policy-drop loop that drops every policy on shared `organizations`, `organization_memberships`, `projects`, and `project_assignments`. This violates the requirement to preserve the production policy inventory and effective permissions.
2. `20261118000001_0ch_studio_os_schema.sql` contains baseline assumptions and legacy function/trigger behavior that are not a production retrofit; the historical source must not be rewritten or replayed against production.
3. The production schema snapshot does not contain the delivery tables. The Stage A additive schema reference and Stage B authorization package are review artifacts, not an already-applied database contract in this repository.
4. The frontend now expects the reviewed Stage B RPC contract and a stored-version marker (`uploaded_at`). Those database objects are not present in the current historical migration chain as a safe, approved additive migration.

For those reasons, no SQL file was added under `supabase/migrations`. Doing so would imply a deployable migration path that has not been reconciled. No existing migration was edited, deleted, renamed, reordered, or replayed. A safe database implementation must be prepared as a separate additive migration set after exact Stage A table definitions, client-membership semantics, privileges, and legacy-preservation checks are brought into the repository and reconciled. It must remain unexecuted until a disposable-restore validation is separately authorized.

## Required database contracts before the UI can be enabled

The following signatures and semantics are the app integration contract. They are not claimed to exist in the database yet.

| RPC | Required behavior |
|---|---|
| `delivery_submit_client_input(p_request_id uuid, p_response_text text)` | Validate caller's exact project/client scope and update only the addressed input request. |
| `delivery_complete_client_task(p_task_id uuid)` | Permit exact-client `client_admin` and assigned exact-client `client_contributor` only for a pending client-visible client action. |
| `delivery_record_client_approval(p_review_request_id uuid, p_decision delivery_approval_status, p_comments text, p_disclaimer_acknowledged boolean)` | Lock the shared `project_files` row before the review row; revalidate same-project file/version, current version, stored state, exact-client access, pending status, and acknowledgement. |
| `delivery_get_client_billing_links()` | Return active billing links scoped to the caller's exact client membership/project, not organization-only membership. |
| `delivery_register_file_version(p_project_file_id uuid, p_original_filename text, p_mime_type text, p_size_bytes bigint)` | Return `id`, `version_number`, and `storage_path`; lock the file row; register only the next version; idempotently return the caller's matching pending version for retry; deny mismatched pending attempts; deny contractor registration for `owner_prep`. |
| `delivery_finalize_file_version_upload(p_project_file_version_id uuid)` | Verify the Storage object exists at the exact registered path and its trusted Storage metadata matches size and MIME; do not trust a client-supplied checksum; set `uploaded_at` only after verification. |
| `delivery_create_review_request(p_project_id uuid, p_file_version_id uuid, p_request_message text)` | RPC-only creation; lock the project-file row; require manager authority, caller binding, same-project current stored version, and `client_review` visibility. |

Review-request direct authenticated INSERT/UPDATE/DELETE must remain denied. Version and approval direct authenticated DML must remain denied. Pending versions must not be signed, downloaded, or reviewed. Retry must never advance the version counter a second time or overwrite an existing object.

## Validation status

- Static source inspection: performed.
- Static contract conditions: inspected against the branch source; the standalone Node script has **not** been run.
- TypeScript build/lint: not run.
- Unit/integration tests: not run.
- PostgreSQL role matrix/concurrency/catalog tests: not run.
- Supabase Storage API tests: not run.
- Production schema, data, policies, functions, triggers, grants, and buckets: untouched.

## Release gate

This branch is a review candidate, not a deployable release. Do not deploy the frontend or apply migrations until the database contract above is implemented in a safe additive path, the historical migration hazard is resolved without rewriting applied history, and the complete test suite passes against a disposable production-schema restore. Production deployment remains a separate explicit authorization.
