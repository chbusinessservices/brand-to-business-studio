# Asset 6 — Client Delivery System

## Purpose

Turn an accepted CH proposal into a controlled, repeatable client experience: onboarding, project scope, milestones, client actions, requested inputs, secure file exchange, review and approval, billing links, and handover.

This asset follows the approved sequence:
1. Foundation
2. Product Development
3. Digital Infrastructure
4. Sales Infrastructure
5. Client Acquisition
6. **Client Delivery**
7. Recurring Revenue
8. Expansion

## Access model: six organization roles

Roles are organization memberships, not values a user can assign to themselves. Membership writes are performed through owner-controlled server functions. The platform's existing owner allowlist remains the authority for CH-level administration.

| Role | Project access | Permitted work |
|---|---|---|
| owner | All projects in the organization | Manage projects, team membership, assignments, milestones, tasks, files, review requests, billing links, and internal notes |
| team_member | All projects in the organization | Manage delivery work, assignments, files, review requests, and internal notes; cannot create organization memberships |
| contractor | Assigned projects only | Work on assigned delivery items, read internal project context, and upload a new version to an existing file record |
| client_admin | All projects in the client organization | View client-facing scope and progress, invite client contributors / billing contacts, submit inputs, complete client actions, review files, and access billing links |
| client_contributor | Assigned projects only | View client-facing project content, submit requested inputs, complete client actions, and review files assigned to them |
| client_billing | No general project or file access | Retrieve active billing links through the narrow billing-only function |

No anonymous access is granted. A client role never receives access to internal notes or owner-preparation material. Contractor access is assignment-scoped. A client contributor is assignment-scoped.

## Delivery workflow

1. **Accepted** — a qualified inquiry is converted into an organization and project by an authorized CH owner.
2. **Onboarding** — record the objective, agreed scope, exclusions, primary contact, target date, and initial payment/billing link.
3. **Plan** — create milestones and internal tasks; create client-visible actions and input requests where needed.
4. **Execute** — assigned CH staff and contractors update delivery tasks and upload versioned files to private storage.
5. **Review** — CH sends a specific file version for client review. Decisions apply to that exact version only.
6. **Revise** — uploading a later version supersedes any still-pending review of the older version. The new version requires a new review request.
7. **Handover** — publish client-visible deliverables, record handoff notes, close outstanding actions, and complete the project.
8. **Follow-up** — prepare the transition to Asset 7 recurring revenue.

## Data model

The first migration adds:
- organizations and organization memberships;
- projects and project assignments;
- milestones, tasks, and client input requests;
- project file records and immutable file-version records;
- version-specific review requests and approval decisions;
- separate billing links;
- private internal notes and an append-only delivery audit trail.

## Security boundaries

- Row-level security is enabled on every delivery table.
- Membership creation is restricted to owner-controlled functions; users cannot grant themselves roles.
- Project access is checked against organization membership and, for contractors/client contributors, project assignment.
- Internal notes and owner-preparation material are never exposed to client roles.
- Billing-only users retrieve billing links through a narrow function, not general project reads.
- Storage bucket `ch-client-delivery` is private. Files are scoped by project and file IDs in the object path.
- Uploads are limited to 25 MB and an explicit document/image MIME allowlist. File versions are immutable and sequential.
- Approval decisions are append-only and tied to a specific file version. They are review records, not electronic signatures, contracts, or legal acceptance.
- Client actions use narrow RPC functions rather than broad table-update permissions.

## Connected interfaces

The initial authenticated interfaces are now implemented in the application:

- **CH Internal Workspace** — `/workspace`: client organization and project navigation; project scope and status; milestones and task status; client information requests and response review; organization membership and project assignment controls; private notes; document upload/versioning; version-specific review requests; billing-link management; handover summary; and delivery activity.
- **Client Portal** — `/portal`: client-facing project objective, scope and exclusions; milestones and assigned client actions; information-request responses; client-visible documents; signed file access; version-specific approve/request-changes actions with an acknowledgement; handover summary; and active billing links.
- Sign-in routing sends CH staff to the internal workspace and client members to the portal. Both routes remain behind the existing authenticated route guard.
- The same Supabase tables and RLS policies back both interfaces. The UI is not treated as the security boundary.

Current operational limits:
- Membership setup accepts an existing Supabase user ID. An invitation email / first-time user provisioning workflow is not yet implemented.
- The first file upload and subsequent version upload flows are browser-initiated and rely on private-bucket RLS plus the database metadata checks. They still require staging verification and a hardened server-side upload lifecycle before customer documents are used.
- Signed file links are short-lived (60 seconds) and are created only after the storage read policy allows access.
- Payment URLs are managed as links only; there is no payment-provider integration, reconciliation, or automated paid-status update.
- The current UI uses a narrow untyped Supabase boundary for the new delivery tables until the migration is applied and generated database types are refreshed.

## Remaining implementation and release gates

This migration is the database/security foundation, not the complete client-delivery launch. Before enabling client accounts:
1. Add authenticated internal workspace and client portal screens.
2. Add server-side project creation, membership invitation, file-upload validation, signed-download, and billing-link management flows.
3. Add generated Supabase types from the applied database schema.
4. Test with two separate client organizations and one contractor; verify cross-client isolation, assignment boundaries, internal-note secrecy, no self-elevation, and storage denial for unauthorized users.
5. Apply the migration to the correct Supabase project and verify it in a staging environment before production.

Do not invite real clients or upload real client documents until those release gates pass.
