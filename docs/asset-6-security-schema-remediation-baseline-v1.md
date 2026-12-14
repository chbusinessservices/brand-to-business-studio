# Asset 6 Security and Schema Remediation Baseline v1.0

**Status:** Design and reconciliation baseline; implementation blocked  
**Basis:** Lovable architecture review A6-01 through A6-13 and the Asset 6 audit/runbook documents in this repository  
**Authorization:** This document does not authorize source edits, migration edits or application, SQL execution, environment changes, testing against hosted systems, or deployment.

## 1. Purpose and release decision

This baseline converts the independent Lovable review into traceable design invariants and acceptance criteria. The delivery-owned project root remains the target architecture direction. Asset 6 must not proceed to schema rollout or frontend cutover until the two critical authorization findings are resolved in an approved design and the relevant environment contracts have been independently inventoried.

The review is repository evidence. It does not establish the current production, staging, or local database state. Criteria below are requirements for a future implementation and its evidence; they do not claim that any criterion currently passes.

## 2. Evidence classification

Use these labels in follow-up work:

- **Repository-verified:** directly described by the reviewed migration, application, test, or documentation content.
- **Historical report:** a prior inventory or audit document describes an environment, but the current state has not been re-read independently.
- **Unverified environment risk:** a concern that requires current database, storage, or deployment evidence.
- **Design decision:** a behavior that product/security owners must settle before implementation.

Lovable reported that its review did not inspect live production, staging, or database state. The repository's own Asset 6 documents also contain differing descriptions of migration prerequisites, policy replacement, RPC names, and local test status. Treat those differences as reconciliation items, not as proof that one document represents the deployed system.

## 3. Target architecture and non-negotiable invariants

### 3.1 Data ownership

1. Asset 6 delivery records belong to a delivery-owned project root, provisionally named `delivery_projects`.
2. Each delivery project references the verified organization identity. All milestones, tasks, client-input requests, files, versions, reviews, approvals, internal notes, billing links, and audit events reference that delivery project root.
3. Legacy `public.projects` is not repurposed for Asset 6. Any mapping to legacy projects or clients is explicit, cardinality-defined, and tenant-consistent.
4. Shared organization or membership changes are narrowly enumerated. No migration removes all policies from a shared table as a substitute for reviewing the effective access model.

### 3.2 Authorization

1. **Deny by default:** each privileged action succeeds only when its complete authorization predicate evaluates explicitly to `true`; `false` and `NULL` both deny.
2. **Actor binding:** authorization uses the authenticated actor (`auth.uid()`). Client-supplied actor IDs cannot select another principal or alter the effective actor.
3. **Platform/tenant separation:** tenant ownership never grants CH staff authority. Internal-organization designation and CH staff provisioning/revocation are controlled by a platform-administration mechanism independent of tenant roles.
4. **Tenant scope:** every delivery read or write is constrained to the project’s owning organization and the actor’s authorized relationship to that project.
5. **Database enforcement:** RLS and narrow RPCs are authoritative. UI capability checks may improve usability but cannot grant access.
6. **No direct privilege writes:** clients cannot directly insert or update memberships, staff designation, role assignments, approval decisions, or other protected state.

### 3.3 Delivery lifecycle

1. File states distinguish reservation/upload, validation, publication, and supersession. A metadata reservation cannot replace the current published version.
2. Downloads, review requests, and approvals require the exact current published version and the actor’s authorized scope.
3. State transitions are atomic, idempotent where retried, and safe under concurrent calls. A stale transition cannot overwrite a newer valid state.
4. Audit evidence remains coherent through archive, purge, and account deletion. Retention and purge rules are explicit.

## 4. Remediation register and acceptance criteria

The criteria define what a future design and implementation must demonstrate. Security tests must include positive and negative cases. Do not mark a criterion complete without recorded evidence tied to a commit/schema version and environment.

### A6-01 — Critical: membership authorization may fail open

**Required invariant:** A membership operation succeeds only if the authenticated actor is explicitly authorized to grant the requested role in the target organization. Any missing membership, unknown role, mismatched actor, unauthorized organization, or `NULL` authorization result is denied.

**Acceptance criteria:**

- An authenticated nonmember cannot create or elevate any membership.
- A tenant owner can grant only the explicitly approved tenant roles; attempts to grant platform/staff or owner-equivalent privileges are denied.
- A permitted CH administrator can perform only the approved role grants.
- Supplying another user's ID as actor or target cannot bypass policy; target-user behavior follows an approved invitation/membership contract.
- Duplicate membership attempts are deterministic and do not create inconsistent roles.
- Function owner, `SECURITY DEFINER` setting, `search_path`, overloads, and execute grants are reviewed; unauthorized roles cannot execute privileged variants.

### A6-02 — Critical: tenant ownership may grant CH staff authority

**Required invariant:** No tenant-controlled row, role, RPC, or UI action can grant or revoke CH platform authority or mark a tenant as the internal CH organization.

**Acceptance criteria:**

- Tenant owners cannot modify internal designation, platform staff roles, or staff bootstrap state through table privileges, policies, triggers, or RPCs.
- CH staff status is derived from a separately governed, documented source and cannot be inferred from arbitrary tenant ownership.
- First-admin bootstrap, recovery, rotation, and revocation procedures are documented and require an authorized platform path.
- Tests attempt designation changes and staff escalation through direct table access, every callable function, and cross-organization identifiers; all tenant paths deny.

### A6-03 — High: legacy and delivery project roots conflict

**Required invariant:** Asset 6 owns a separate delivery project root and does not depend on undocumented legacy `projects` columns.

**Acceptance criteria:**

- Approved schema defines the delivery root, organization FK, required columns, lifecycle fields, unique constraints, and deletion behavior.
- Every delivery child FK targets the delivery root.
- Any legacy client/project mapping has defined cardinality, nullability, tenant consistency, and migration behavior.
- Fresh-install and existing-environment designs are both specified; no `CREATE TABLE IF NOT EXISTS` assumption is treated as reconciliation.
- The frontend consumes the delivery-owned project contract.

### A6-04 — High: shared policy replacement may disrupt security

**Required invariant:** Asset 6 changes do not erase or unintentionally weaken policies and grants used by existing application areas.

**Acceptance criteria:**

- A before/after inventory lists policies, table/column grants, function grants, owners, helper functions, and effective permissive/restrictive behavior for every shared object affected.
- Delivery-specific tables use delivery-specific policies wherever practical.
- Each necessary shared-object policy change has an explicit rationale, preserved/removed/added access statement, and regression tests for existing workflows.
- No blanket policy-drop loop is included in an approved migration without a separately approved, complete replacement and compatibility plan.

### A6-05 — High: frontend, RPC, and schema contracts disagree

**Required invariant:** One versioned database contract is authoritative for the application, generated types, and migrations.

**Acceptance criteria:**

- Every frontend RPC/table/column reference maps to an approved definition with matching argument names/types, return shape, grants, and error behavior.
- Generated types come from the approved schema and the delivery data boundary contains no untyped `any` escape hatch.
- The undefined `Client`, `selectedClientId`, and `setSelectedClientId` references reported in an existing preview log are resolved and verified against the target revision before release.
- Contract tests cover all frontend RPC calls, including unauthorized and invalid-state requests.
- No function is assumed to exist in an unversioned external source without an identified owner and version.

### A6-06 — High: upload metadata can become current before validation

**Required invariant:** Only successfully uploaded and validated file versions can become current/published or be reviewed/downloaded.

**Acceptance criteria:**

- Version state explicitly represents reservation, upload-in-progress, validated/published, and superseded or failed states.
- Failed, incomplete, or mismatched uploads do not displace the prior current version or supersede its valid review.
- Finalization verifies trusted storage metadata, path, ownership, expected size/type, and version sequence; it is idempotent.
- Reads, signed URLs, review creation, and approval require an authorized, validated current version.
- A new version cannot inherit approval from a previous version.

### A6-07 — High: approval and task transitions race

**Required invariant:** Every state-changing operation has a single atomic eligibility check and transition; stale or concurrent callers cannot produce contradictory states.

**Acceptance criteria:**

- Approval is serialized against version publication and binds to the exact version and review request.
- Input submission and task completion are conditional on current open/eligible state, with affected-row checks.
- Concurrent duplicate submissions produce one valid result and a deterministic response.
- Review-cycle behavior after “changes requested” is decided: new version versus another round on the same version.
- Historical decisions remain auditable while current approval validity is unambiguous.

### A6-08 — High: upload recovery and storage authorization are incomplete

**Required invariant:** Every uploaded object is private, tenant/project/file/version scoped, recoverable after retries, and unavailable until validated and authorized.

**Acceptance criteria:**

- Bucket privacy, size limits, MIME allowlist, and existing bucket configuration are verified rather than assumed from `ON CONFLICT DO NOTHING`.
- Upload attempts have stable idempotency identifiers, expiry/cancellation behavior, and scoped cleanup for abandoned metadata and objects.
- Insert, update, select, delete, signed-download, and finalization permissions are reviewed across all storage policies and grants.
- Metadata size fields are normalized consistently; MIME checks are not represented as content scanning.
- Signed URL lifetime and revocation limitations are documented; any quarantine/scanning requirement is decided.

### A6-09 — High: deletion conflicts with audit and retention

**Required invariant:** Archive, authorized purge, and account deletion preserve required audit evidence without impossible FK dependencies or accidental data loss.

**Acceptance criteria:**

- Project archival is defined separately from purge.
- Audit events survive deletion of live project rows using durable identifiers that do not require the deleted row to remain present.
- FK actions for approvals, files, actors, and memberships are consistent with the retention policy.
- Account deletion and personal-data deletion behavior is documented, including which records are anonymized, retained, or removed.
- Deletion tests cover approved records, audit triggers, dependent rows, and repeated purge attempts.

### A6-10 — Medium: project, milestone, assignee, and membership integrity is partial

**Required invariant:** Related records cannot refer to entities in different projects/tenants, and assignments remain valid as membership changes.

**Acceptance criteria:**

- A task's project and milestone are guaranteed to belong to the same delivery project, using constraints or equivalent validated enforcement.
- Assignees and primary contacts must satisfy the approved organization/project membership requirements.
- Membership and role changes either update assignment capability state or make stale assignments ineffective immediately.
- Project and task statuses use constrained values and documented valid transitions.

### A6-11 — Medium: role semantics disagree

**Required invariant:** Each role maps to one approved capability set, evaluated in the active organization/project context.

**Acceptance criteria:**

- A signed-off matrix specifies CH staff, tenant owner/admin, contractor, contributor, billing user, and any other role across reads, writes, approvals, files, internal notes, and billing.
- Contributor approval and contractor task/file permissions are explicitly decided.
- A user with memberships in multiple organizations receives capabilities for the selected tenant/project, not a single global role chosen from all memberships.
- Database policies and RPC checks enforce the same matrix; UI controls mirror but do not replace enforcement.
- Cross-tenant and mixed-role tests cover both permitted and denied actions.

### A6-12 — Medium: invitations, billing, and audit coverage are incomplete

**Required invariant:** Identity association, payment state, and material authorization changes have trusted lifecycle and audit contracts.

**Acceptance criteria:**

- Invitations are bound to normalized verified identity, expire, are revocable and single-use, and constrain assignable roles.
- Client-supplied existing user IDs cannot be used to claim another identity or bypass invitation acceptance.
- A billing URL is not treated as proof of payment. Payment status changes require an approved trusted source and idempotent reconciliation, or remain explicitly unverified.
- Membership/role changes, billing changes, internal-note changes, and other material actions are audited with actor, time, target, and appropriate change detail while minimizing sensitive duplication.

### A6-13 — Medium: migration and test process is not reproducible

**Required invariant:** The approved schema can be reproduced and its behavior verified from a declared baseline without inferring environment state from an empty migration ledger.

**Acceptance criteria:**

- One authoritative migration chain, prerequisites, checksums, and supported installation paths are documented.
- Fresh local install and reconciliation of an existing environment are separate procedures.
- Migration application, generated type refresh, RPC contract tests, tenant-isolation tests, storage lifecycle tests, concurrency tests, and deletion tests target the actual current application contract.
- Tests use synthetic data and explicitly guard against hosted URLs/credentials when intended to be local-only.
- A passing result records commit/schema version, environment, commands, timestamp, and artifacts; no prior/older smoke suite is represented as proof for a different contract.

## 5. Required design decisions

These decisions are gates, not frontend implementation details:

| Decision | Required answer |
|---|---|
| Platform administrator | Authoritative identity source; first-admin bootstrap, recovery, rotation, and revocation procedure |
| Tenant owner | Permitted tenant roles and fields; explicit prohibition on platform/staff authority |
| Contributors | Whether they can request or record approvals, and on which materials |
| Contractors | Exact project, task, file, internal-note, and client-visible permissions |
| Project mapping | Relationship, if any, between delivery projects and legacy clients/projects |
| File lifecycle | Reservation, upload, validation, publication, supersession, retry, and cleanup rules |
| Review cycles | Whether changes requested create a new version or a new review round on the same version |
| Completion | Milestones, approvals, handover, and other conditions required to complete a project |
| Billing | Link state versus verified payment evidence and authorized state transitions |
| Retention | Archive, purge, audit preservation, account deletion, and retention duration |
| Invitations | Expiration, revocation, identity binding, single-use acceptance, and role limits |

## 6. Environment reconciliation evidence

Capture a separate dated, read-only inventory for **production**, **staging**, and **local**. Do not assume preview is isolated staging. For every inventory item, attach the environment, collection time, source/query or command, schema/deployment revision if known, and a redacted artifact reference.

| Area | Evidence required |
|---|---|
| Identity | Organization keys, membership uniqueness, role enums, internal designation, staff bootstrap and revocation |
| Schema | Legacy clients/projects and proposed delivery root; columns, types, defaults, nullability, constraints, indexes, FKs |
| Authorization | Policies, table/column grants, function overloads and grants, owner, `SECURITY DEFINER`, `search_path`, triggers, helper definitions |
| Storage | Bucket privacy/limits, full policy inventory, metadata format, object-to-version consistency |
| Migration history | Applied versions/checksums, unmanaged objects, repository divergence; empty ledger is not an empty-schema assertion |
| Application | Deployed revision, generated types, RPC signatures, configuration, schema-cache contract |
| Lifecycle data | Existing mappings, assignments, reviews, approvals, orphan versions/objects, archival and retention requirements |

Classify each object **matching**, **missing**, **divergent**, or **unknown** against the approved contract. Unknown is not equivalent to matching. Do not replay a local chain against production solely because its ledger is empty.

## 7. Work order and authorization gates

1. **Authorization design:** resolve A6-01 and A6-02, including platform bootstrap and a testable deny-by-default model.
2. **Tenant capability model:** settle A6-11 and the tenant/contractor/contributor/billing boundaries.
3. **Schema boundary:** approve the delivery-owned project root and mappings; resolve A6-03 and A6-04.
4. **Database contract:** approve RPCs, constraints, generated types, and frontend contract; resolve A6-05.
5. **Lifecycle design:** approve upload, publication, review, concurrency, audit, deletion, and retention behavior; resolve A6-06 through A6-10 and A6-12.
6. **Environment reconciliation:** collect and classify all three inventories before proposing rollout steps.
7. **Implementation authorization:** only after the above decisions and inventories are reviewed, request explicit authorization for code/schema work and environment-specific verification.
8. **Release gate:** require passing evidence for every applicable criterion, isolated staging verification, owner review, and an application-compatible rollback plan before production change approval.

**Current decision remains blocked.** No implementation, SQL, tests against hosted systems, staging/production change, or deployment is authorized by this baseline.
