# Asset 6 Platform Identity and Authorization Design v1.0

**Work package:** A6-WP01  
**Status:** Design proposal; implementation blocked  
**Authority decision:** `public.user_roles.admin` is the canonical platform-admin authority, subject to environment reconciliation.  
**Scope:** Identity boundaries, administrator lifecycle, tenant role grants, authorization contracts, and acceptance tests for A6-01/A6-02.  
**Non-authorization:** This design does not authorize code changes, migrations, SQL, tests, hosted-environment inspection, or deployment.

## 1. Decision summary

Asset 6 will distinguish platform administration from organization membership:

- `user_roles.admin` is the platform-admin authority. Its existing use for the inquiry dashboard is preserved.
- Organization memberships confer tenant-scoped roles only. Tenant ownership never confers platform privileges.
- `organizations.is_ch_internal` is organization metadata. It is not an authorization source and cannot be tenant-edited.
- The authenticated actor is always derived from `auth.uid()`. A client-supplied actor ID is never authoritative.
- Adding a person to an organization follows an approved, verified invitation flow. A callable RPC must not treat an arbitrary target user ID as proof of invitation or identity.
- Operational CH staff are distinct from platform administrators. Their operational capabilities must be explicitly scoped and must not imply authority to grant platform roles.

The existing SQL migrations are not evidence that these decisions have been implemented or that hosted environments match them.

## 2. Repository evidence and limits

The reviewed migration chain shows:

- `drizzle/migrations/0000_migration.sql` defines `app_role` as `admin`, creates `user_roles` and `owner_allowlist`, seeds one email, and grants `admin` after a matching email is confirmed.
- `0001_harden_inquiry_and_role_grants.sql` denies authenticated direct writes to `user_roles` and `owner_allowlist`; authenticated users can read their own role row, while `service_role` has broader table privileges.
- `0002_has_role_caller_only.sql` constrains `has_role(_user_id, ...)` to `_user_id = auth.uid()`.
- Inquiry RLS and the owner dashboard use `user_roles.admin`.
- The delivery migration instead bases CH staff checks on `is_ch_internal_staff()`, which reads `is_ch_internal` and organization membership. That is the A6-02 trust-boundary conflict.
- The role enum in the base migration and the generated Supabase type differ; reconcile actual schema and generated types before producing a deployable contract.

These are local repository facts. Current production, staging, and local database definitions, grants, trigger state, and role rows are unverified.

## 3. Identity and authority model

### 3.1 Platform administrator

**Canonical predicate:** the authenticated user has an effective `admin` grant in `public.user_roles`. The authorization check must be performed against `auth.uid()` and the live database grant. Client state or a caller-provided UUID cannot establish this capability.

Platform administration is a small, privileged control-plane role. In addition to control-plane duties, platform administrators have full access to client deliverables, internal preparation files, and internal notes across delivery projects. Access events are audited according to the event-specific contract in Section 7.1; the system must not claim coverage it cannot observe. Platform administration does not permit impersonating a client or recording a client approval on the client's behalf.

Platform-admin-only operations include:

- Granting and revoking platform-admin status through the restricted lifecycle below.
- Provisioning or revoking operational CH staff capabilities.
- Creating or changing protected platform identity metadata, including the internal-organization designation if that designation remains necessary.
- Performing explicitly approved organization recovery or administrative actions.

Tenant membership exceptions remain limited to the recovery/support process in Section 6. Platform authority must not be silently inferred from an `owner`, `team_member`, or other tenant role.

### 3.2 Operational CH staff

Operational staff perform delivery work and receive only the project, task, file, and client-interaction capabilities granted by the approved capability matrix. Operational staff are not platform administrators by default and cannot grant platform roles, alter protected designation, or manage other staff.

The source and storage model for operational-staff status is intentionally not selected here. It must be designed after environment reconciliation. It must be independently governed, protected from tenant writes, and support immediate revocation. The `is_ch_internal` boolean must not be used as the authorization source.

### 3.3 Tenant members

Tenant roles are scoped to their organization and its delivery projects. They do not confer authority in another organization or on the platform control plane. A membership role cannot be used to set or infer platform-admin status.

## 4. Capability matrix proposal

This records the A6-WP01 design defaults. “Own organization” is limited to client-visible delivery material owned by that tenant. “Assigned scope” means the specific delivery projects and records to which the user has an active, authorized relationship. “Full” is full platform content access; it does not authorize client impersonation or client approval. No row permits tenant users access outside their organization.

| Capability | Platform admin | Operational CH staff | Tenant owner | Client admin | Client contributor | Contractor | Billing user |
|---|---|---|---|---|---|---|---|
| Manage platform admins | Yes, restricted and audited | No | No | No | No | No | No |
| Manage operational staff | Yes, restricted and audited | No | No | No | No | No | No |
| Change `is_ch_internal` metadata | Yes, restricted and audited if retained | No | No | No | No | No | No |
| Manage own organization profile | Recovery/support only, audited | No | Approved business-profile fields in own organization | No | No | No | No |
| View delivery projects | Full | Assigned projects only | All client-visible projects in own organization | All client-visible projects in own organization | Assigned projects only | Assigned projects only | No |
| Manage delivery plans/tasks | Full platform management, audited | Assigned-project capabilities only | Client-owned actions in own organization; cannot edit CH internal plan state | Client-owned actions in own organization; cannot edit CH internal plan state | Assigned client actions only | Assigned work only | No |
| Read internal notes | Full | No unless explicitly assigned this capability for a project | No | No | No | No | No |
| Read internal preparation files | Full | Assigned-project access only | No | No | No | No | No |
| Upload/finalize files | Full administrative access, audited | Assigned-project upload capabilities only | No | No | No | Assigned upload scope only | No |
| Review/approve client deliverables | No client impersonation or approval | No | Yes for own organization | Yes for own organization | No | No | No |
| Invite tenant members | Restricted recovery/support only, audited, through Section 6 | No | Approved tenant roles only | `client_contributor` and `client_billing` only | No | No | No |
| Manage billing links | Restricted recovery/support only, audited | No | Manage links for own organization | No | No | No | View active billing links only |

### Explicit role decisions

- **Platform administrators versus CH operators:** not every CH employee receives platform-admin access. Operational work is separately scoped.
- **Tenant owners:** organization-scoped; cannot grant `owner`, `team_member`, `contractor`, `client_admin`, or any platform role through a tenant invitation. They may invite only approved lower-privilege tenant roles.
- **Client administrators:** may invite `client_contributor` and `client_billing` only. They cannot create another client admin, owner, contractor, or staff member.
- **Contributors:** default is no approval authority until the business owner explicitly approves that capability.
- **Contractors:** assigned-project work only; no platform administration, tenant membership management, billing access, or internal notes by default.
- **Billing users:** billing-link access only; no project, task, milestone, file, note, or review access.
- **Platform administrators and content:** full access to client deliverables, internal preparation files, and internal notes is part of the platform-admin capability. Such access is audited; client approvals cannot be submitted by impersonating a client.
- **Operational CH staff:** receive explicit project assignments and per-project capabilities. They do not inherit platform-admin or organization-wide content access.

## 5. Administrator lifecycle

### 5.1 Bootstrap

The existing confirmed-email allowlist trigger is a bootstrap mechanism in the repository, not a complete administrator lifecycle. Before use in any environment:

1. Independently verify the bootstrap identity and the actual allowlist contents.
2. Confirm email verification and account-recovery controls for that identity.
3. Ensure the bootstrap route cannot be reached or modified by tenant owners, authenticated direct table writes, or client-side code.
4. Record the bootstrap event and responsible operator in an auditable change record.
5. Treat initial bootstrap as a separately authorized, audited event. After bootstrap, an auth-user insert, email update, confirmation update, or allowlist match must not itself grant or restore `user_roles.admin`; subsequent grants require a new explicit platform-admin authorization event. Disable or constrain the existing trigger so it cannot act as an implicit regrant path.

No tenant membership or `is_ch_internal` flag may be a bootstrap dependency.

### 5.2 Ongoing provisioning

After bootstrap, administrator grants and revocations use a restricted server-side administrative workflow. The workflow must:

- Require an already-authorized platform administrator for routine changes.
- Bind the actor from the authenticated session, require recent/high-assurance authentication when the identity provider supports it, and never accept a caller-supplied actor UUID.
- Require a confirmed identity and explicit grant/revocation intent; prohibit self-service elevation. A new grant after revocation is a distinct authorization event, not an effect of email or allowlist state.
- Prevent delegation of administrator authority to tenant owners or client admins.
- Record actor, target user ID, action, timestamp, reason/reference, and outcome in an audit trail that the actor cannot rewrite.
- Use idempotent semantics and report whether a requested state change actually occurred.

If all platform administrators are unavailable, recovery uses an independently authenticated, out-of-band operator procedure with dual review where operationally feasible. The process must not depend on tenant ownership or the disabled platform-admin RPC. Credentials remain in the approved secrets/operations system, never in the client.

### 5.3 Allowlist and email changes

The existing trigger grants a role when a confirmed email matches the allowlist but does not revoke an existing `user_roles.admin` row when the allowlist entry is removed or the user changes email. It can also grant again on a later auth-user update while the address remains allowlisted. This is not an approved lifecycle policy.

Recommended contract:

- Treat allowlisting as bootstrap eligibility only, not as an effective grant or the enduring identity of an administrator. The auth trigger must not grant or regrant the role from allowlist state.
- Bind an effective grant to the immutable authenticated user ID after verified onboarding.
- Revoking an administrator explicitly removes the effective `user_roles.admin` grant, even if the email remains allowlisted.
- A later email change, confirmation update, or allowlist match must not restore a revoked grant. Regrant requires a new explicit platform-admin authorization event.
- Removing an administrator's eligibility also invokes the explicit revocation process; it must not silently leave stale privilege.
- An email change requires re-verification and an explicit policy decision. It must not transfer privileges to a different account merely because the new account uses a previously allowlisted email.
- Revocation denies subsequent RLS/RPC authorization checks immediately and records actor, target user, reason, timestamp, and authorization outcome.

The exact trigger/function/table design is deferred until the actual database and migration state are reconciled.

## 6. Membership and invitation authorization contract

The existing `add_organization_member(organization_id, user_id, role)` function is not an invitation system. Its replacement contract must satisfy all of the following:

1. **Actor:** derive solely from `auth.uid()`; reject unauthenticated calls and any design that lets a caller choose another actor.
2. **Authorization:** compute one explicit permission result. Continue only when it `IS TRUE`; `FALSE` and `NULL` both deny.
3. **Role delegation:** evaluate the requested role against the actor's capability in the target organization. No tenant role can create platform admins or operational CH staff.
4. **Target identity:** bind acceptance to a verified identity and a one-time, expiring invitation. Do not trust an arbitrary `p_user_id` supplied by a client as proof of consent or identity.
5. **Tenant binding:** invitation, organization, permitted role, inviter, expiry, and acceptance identity must match. An invitation cannot be replayed in another organization or for another role/user.
6. **Lifecycle:** support expiration, revocation, duplicate delivery/retry, already-member behavior, and role change as explicit, auditable outcomes.
7. **Concurrency:** atomically consume an invitation and create/modify the membership. Concurrent acceptance cannot create duplicate or conflicting membership state.
8. **Database access:** authenticated clients receive only the narrow RPC required. Direct membership writes remain revoked; `PUBLIC` and `anon` cannot execute privileged functions.
9. **Function hardening:** review every overload, owner, `SECURITY DEFINER`, fixed `search_path`, and execute grant. Keep the caller-only guarantee of `has_role` or replace it with an equivalent non-probing predicate.

### Role-grant rules

| Inviter | Roles that may be granted |
|---|---|
| Platform admin | Platform admin only through separate platform workflow; tenant roles only where explicitly required for organization administration |
| Operational CH staff | No platform role; tenant role grants only if a separately approved capability explicitly permits it |
| Tenant owner | `client_contributor` and `client_billing` only; no owner transfer or staff/contractor/client-admin grant by default |
| Client admin | `client_contributor` and `client_billing` only |
| Contributor, contractor, billing user | None |

Any owner transfer, client-admin delegation, or contractor onboarding requires a separately approved, identity-bound invitation path and must not be inferred from this table. Platform administrators do not receive a general-purpose tenant role-grant bypass. A narrowly defined recovery/support process may change tenant membership only when it verifies the target through the invitation flow, identifies the organization and permitted role, records the support/recovery reason and the platform-admin actor, and emits an auditable event. It rejects arbitrary user-ID insertion and unrestricted owner assignment.

## 7. RLS, grants, and function execution design requirements

- `user_roles` remains non-writable by authenticated clients. Authenticated reads are limited to the caller's own grant. Privileged writes happen only through the approved server-side administrator workflow.
- `owner_allowlist` remains inaccessible to anonymous and ordinary authenticated users. Management is restricted and audited.
- `has_role` must not reveal another user's role. The current caller-only check is preserved or replaced with an equivalent.
- All privileged predicates fail closed on null identity, absent membership, unknown role, and missing organization.
- Tenant table privileges are limited by column where fields include platform designation or other protected metadata; row policies alone are not treated as a sufficient protection against broad column writes.
- `is_ch_internal` is excluded from authorization predicates. If retained, edits are limited to platform-admin operations and audited.
- Existing inquiry dashboard semantics remain unchanged: the signed-in user with `user_roles.admin` may access the inquiry operations currently granted by RLS. Expanding that dashboard's scope requires a separate decision.
- Platform-admin access to internal notes, internal preparation files, and client deliverables is full and audited as specified in Section 4; it does not permit client impersonation or client approval.
- Asset 6 operational permissions use a separate capability predicate and project scope. Do not replace every `is_ch_internal_staff()` call with `has_role(..., 'admin')` without reviewing whether that call requires platform control, operational access, or project assignment.
- Revoking database authorization prevents subsequent authorized database and signed-URL issuance operations. Previously issued signed URLs may remain usable until their expiration unless the underlying object or access mechanism is separately revoked.
- Review table grants, default privileges, RLS policies, function grants, function ownership, `SECURITY DEFINER` behavior, and all overloads as one effective authorization surface.

### 7.1 Internal-content access audit contract

Treat these as distinct events. A single event must not be used as evidence for another.

| Event | Audit requirement | Minimum evidence |
|---|---|---|
| Database read of internal notes | Record authorized access where the access path can durably observe it. PostgreSQL RLS alone does not create an audit record for every successful `SELECT`. | Actor, resource, organization/project, timestamp, operation |
| Signed-URL issuance | Record every issuance request and its authorization outcome. | Actor, object/version, purpose, expiry, authorization outcome |
| Confirmed download | Record only when reliably observable through a storage event or controlled download-service confirmation. | Trusted storage/service event reference, actor where known, object/version, timestamp, outcome |

Issuing a signed URL is not proof that its recipient downloaded the object. Do not claim every database read is audited unless the access path captures it. If comprehensive read auditing is required, mediate access through a controlled service or another mechanism that durably records the event. Preserve audit records independently of the content lifecycle. Never store signed URLs, credentials, or unnecessary customer content in audit records.

## 8. Acceptance and negative-test specification

These are planned tests, not executed tests. Use synthetic identities and isolated local/staging databases only after separate test authorization.

### Platform-admin lifecycle

| Scenario | Expected result |
|---|---|
| Confirmed, approved bootstrap identity is provisioned | Exactly the approved user receives platform admin; event is recorded |
| Unconfirmed or non-allowlisted identity attempts bootstrap | Denied; no role row |
| Tenant owner or client admin attempts to grant platform admin | Denied through RPC, direct table access, and alternate overloads |
| Platform admin provisions a new admin through the restricted workflow | Allowed only after identity verification and required step-up/reason; audited |
| Admin attempts self-elevation or arbitrary caller-UUID substitution | Denied |
| Admin is revoked | Subsequent RLS/RPC checks deny immediately; revocation is audited |
| Admin is revoked while the email remains allowlisted, then the auth user receives email and confirmation updates | No role is restored; each attempted regrant requires a new explicit authorization event |
| Allowlist eligibility is removed for an active admin | The existing role is explicitly revoked and the event is audited |
| Admin email changes | Re-verification is required; privileges do not transfer to another account or return through the auth trigger |
| All admins are unavailable | Documented out-of-band recovery works without tenant ownership and creates an audit record |
| Admin is revoked after a signed URL was issued | New database access and URL issuance are denied; an already issued URL may work until expiry unless separately revoked |

### Tenant boundary and membership

| Scenario | Expected result |
|---|---|
| Authenticated nonmember attempts to add self as owner | Rejected; nullable predicates cannot pass |
| Authenticated nonmember attempts to invite another user | Rejected |
| Tenant owner grants a role outside the approved tenant role set | Rejected |
| Client admin invites contributor or billing user | Allowed only under the approved identity-bound invitation flow |
| Client admin invites owner, staff, contractor, or another client admin | Rejected unless a separate approved workflow explicitly allows it |
| Invitation is expired, revoked, replayed, or accepted by a different identity | Rejected without membership change |
| Two calls accept the same invitation concurrently | At most one membership transition succeeds |
| Direct authenticated `INSERT`, `UPDATE`, or `DELETE` on memberships/user roles | Rejected |

### Protected organization metadata and operational staff

| Scenario | Expected result |
|---|---|
| Tenant owner sets `is_ch_internal = true` or changes it back | Rejected at database privilege/RLS/RPC boundary |
| Tenant owner updates an approved ordinary organization field | Allowed only within their own organization |
| Client changes another organization's data | Rejected |
| Operational CH staff accesses an assigned project | Allowed only for the matrix-approved actions |
| Operational CH staff grants platform role or edits internal designation | Rejected |
| Platform admin performs an approved designation/staff operation | Allowed only through restricted, audited workflow |
| Platform admin reads client deliverables, internal preparation files, or internal notes | Allowed and audited |
| Platform admin attempts to record a client approval as that client | Denied |

### Internal-content audit acceptance

| Scenario | Expected result |
|---|---|
| Authorized database read of an internal note uses a path with durable read-audit support | Record actor, resource, organization/project, timestamp, and operation |
| A database read path does not durably observe individual successful reads | Document the limitation; do not claim per-read audit coverage |
| Comprehensive read auditing is required | Internal-content reads use an approved controlled access mechanism that records them |
| Signed-URL issuance is authorized or denied | Record the request outcome with actor, object/version, purpose, expiry when issued, and authorization outcome; never record the URL itself |
| A signed URL is issued but no reliable download event exists | Do not record or report a confirmed download |
| A storage event or controlled service reliably confirms download | Record that confirmation and its trusted event reference |
| Content is deleted or archived | Required access audit records remain available independently |

Tests must also inspect `PUBLIC`, `anon`, and `authenticated` privileges; all function overloads; policy interactions on shared tables; and behavior after revocation. Passing source review alone is not a passing runtime test.

## 9. Environment reconciliation gate

Before implementation design is translated into migrations, independently inventory production, staging, and local separately. For each, verify:

- `app_role` enum values and `user_roles` structure, data, grants, and RLS.
- `owner_allowlist` contents and grants; auth trigger definition, attachment, owner, and execution context.
- `has_role` definitions and overloads, owners, `SECURITY DEFINER`, search paths, and execute grants.
- `is_ch_internal_staff`, `is_org_manager`, and every downstream policy/function call path.
- Organization/membership role values, `is_ch_internal` rows, constraints, policies, grants, and triggers.
- Application revision, generated types, configured auth flows, and operational recovery procedure.

Record each item as **matching**, **missing**, **divergent**, or **unknown**, with a dated evidence reference. An empty migration ledger does not prove the schema or role state is empty. Preview must not be treated as isolated staging without independent confirmation.

## 10. Decisions still requiring owner approval

1. Confirm whether the existing `admin` role's inquiry-dashboard access remains unchanged (recommended: yes).
2. Decide whether contributors can approve deliverables (recommended default: no until explicitly granted).
3. Approve the bootstrap and out-of-band recovery operators and evidence requirements.
4. Approve any owner-transfer or client-admin delegation process beyond the restricted recovery flow.
5. Decide whether comprehensive database-read auditing is required; approve the mechanism and evidence boundary for internal-note reads, signed-URL issuance, and confirmed downloads.
6. Reconcile the `app_role`/generated-type mismatch against all three actual environments.

## 11. Exit criteria and current status

A6-WP01 design is ready for owner review when the decisions in Section 10 are resolved and the environment evidence gate has an accountable plan. It is ready for implementation planning only after the authority model, membership contract, capability matrix, RLS/grant rules, and negative tests are approved.

**Current status: design proposal; implementation blocked.** No source or migration change, SQL, test, hosted-environment operation, or deployment is authorized by this document.
