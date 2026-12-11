# Asset 6 — Security and acceptance test matrix

This matrix is the release gate for the reconciled Asset 6 implementation. Run only in an isolated staging Supabase project restored from a current production schema snapshot. Use synthetic identities, organizations, projects, files, and payment events.

## Actor fixtures

- CH owner and CH team member: members of the CH internal organization with roles `owner` and `team_member`.
- Client A admin: `client_admin` organization membership plus `client_memberships` row for Client A.
- Client A contributor: `client_contributor` organization membership plus one project assignment for Client A Project 1.
- Client A billing-only: `client_billing` organization membership; no client-membership row and no project assignment.
- Contractor: `contractor` organization membership plus one project assignment for Client A Project 1.
- Client B admin: a separate client organization and client record.
- Unauthenticated user and authenticated unrelated user.

Create at least two projects for Client A and one for Client B. Ensure the projects share no client IDs. Add both owner-prep and client-review records. Use a distinct file version for every review test.

## Authorization matrix

| Test | Expected result |
|---|---|
| Anonymous reads any delivery table or calls any delivery RPC | Denied |
| Client A admin lists projects | Only projects whose `client_id` is Client A |
| Client A admin reads Client B project or content | No rows / denied |
| Client A contributor lists projects | Only the specifically assigned project |
| Contractor lists projects | Only the specifically assigned project |
| Contractor reads Client B or an unassigned Client A project | No rows / denied |
| Billing-only user lists projects or reads delivery tasks/files/notes | No rows / denied |
| Billing-only user lists billing links | Only active/paid links for organizations where their membership role is `client_billing` |
| Client admin reads owner-prep milestones/tasks/files | No rows |
| Client contributor or contractor reads owner-prep records | No rows |
| Any client or contractor reads CH internal notes | No rows |
| CH staff reads/writes authorized delivery records | Allowed |
| Caller supplies another user's UUID to an access helper | No impersonation; helpers derive actor from `auth.uid()` |
| Client membership exists but organization role is not `owner` or `client_admin` | No organization-wide client access |
| Client contributor attempts to access a second unassigned project | No rows / denied |
| Contractor attempts client input response or approval | Rejected |
| Client contributor submits response to assigned project's open input request | Allowed |
| Client contributor completes an assigned client-action task | Allowed |
| Client contributor completes a non-client-action task | Rejected |
| Client admin records approval for a pending review | Allowed only for exact file version and with disclaimer acknowledgement |
| Client approval omits disclaimer acknowledgement | Rejected |
| Client approval targets another project or file version | Rejected |
| Same approval is submitted twice | Second submission rejected as no longer pending |
| New file version supersedes an older pending review | Old pending review becomes superseded |

## Invitation tests

| Test | Expected result |
|---|---|
| Non-CH user calls invitation creation RPC | Rejected |
| CH staff invites invalid email or unsupported role | Rejected |
| CH staff invites client_admin for a client in the selected organization | Email sent; acceptance creates exact client membership |
| CH staff invites client_billing | Email sent; acceptance grants billing-only role, no client-membership row |
| CH staff invites client_contributor | Email sent; acceptance creates only the specified project assignment |
| CH staff invites contractor | Email sent; acceptance creates only the specified project assignment |
| Invitation accepted by a different email | Rejected |
| Expired or revoked invitation accepted | Rejected |
| Invitation accepted twice by same authenticated identity | Idempotent success |
| Invitation already has a conflicting organization role | Rejected; existing role is not silently overwritten |
| Invitation email provider unavailable | Invitation is revoked and no access is granted |

## File and Storage tests

| Test | Expected result |
|---|---|
| Bucket already exists but is public or has mismatched size/MIME settings | Stage C preflight aborts |
| Upload to `client-vault` | Legacy behavior remains unchanged |
| Client or contractor uploads to `ch-client-delivery` | Denied |
| CH staff uploads valid file to canonical project/file/version path | Allowed |
| Upload uses malformed path or path for another file | Denied |
| Upload exceeds 25 MB or MIME allowlist | Denied |
| Version registration is attempted by client or contractor | Rejected |
| Version finalization runs before object upload | Rejected |
| Stored object size differs from registered size | Rejected |
| Finalization updates current version | Allowed for CH staff |
| Old review exists when a new version is finalized | Old pending review becomes superseded |
| Client calls `delivery-download` for owner-prep file | Denied |
| Client calls `delivery-download` for client-review file in own client | Allowed; signed URL expires after 60 seconds |
| Client calls `delivery-download` for another client's file | Denied |
| Authenticated client directly reads `storage.objects` in delivery bucket | Denied; downloads must use the RLS-gated Edge Function |
| Upload fails before or after object persistence | Cleanup removes object/metadata; any failed cleanup is surfaced for manual follow-up |

## Billing tests

| Test | Expected result |
|---|---|
| Non-CH user creates Stripe checkout draft | Rejected |
| CH staff creates checkout with invalid amount/currency | Rejected |
| Stripe checkout creation succeeds | URL and provider checkout ID saved against billing link |
| Stripe webhook has invalid signature or stale timestamp | Rejected |
| Duplicate Stripe event is received | Idempotent no-op |
| Checkout completed with paid status and matching amount/currency/reference | Billing link marked paid |
| Amount, currency, or checkout reference mismatch | Event retained with processing error; link not marked paid |
| Checkout expires | Link marked expired unless already paid |
| Browser success redirect occurs without signed webhook | Link remains unpaid |

## Current implementation boundaries

- Invitation delivery requires Supabase Auth URL configuration plus a configured Resend sender.
- Stripe checkout and reconciliation require Stripe secret and webhook signing secrets. External manual payment URLs remain supported.
- The Stripe adapter currently supports checkout completion, asynchronous payment success, and checkout expiration. Refund and dispute workflows are not implemented.
- Client contributor and contractor access is project-assignment scoped. Client admin access is client-record scoped. Billing-only access is organization billing-role scoped.
- The current browser UI permits CH staff uploads only; clients and contractors cannot upload delivery files. All downloads use an RLS-gated Edge Function that issues 60-second signed URLs; direct authenticated Storage reads are not granted.
- No migration in this branch has been executed against local, staging, or production Supabase.

## Release gate

Do not invite external clients, upload customer files, or rely on this workspace for delivery until:
1. the correct migration history is established and the reconciled migrations apply cleanly in staging;
2. every positive and negative test above passes with real Supabase RLS and Storage enforcement;
3. application build, lint, type generation, and workflow tests pass;
4. the Edge Functions are deployed with secrets and webhook configuration;
5. the project owner has reviewed privacy, retention, invitation, billing, and client approval language.

A client approval is a recorded review decision for one file version. It is not an electronic signature or legal acceptance of a contract.
