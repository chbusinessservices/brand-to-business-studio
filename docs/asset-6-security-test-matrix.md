# Asset 6 — Security and acceptance test matrix

Run this in a staging Supabase project after applying the Asset 6 migration. Use synthetic users and documents only.

## Test actors

- CH owner: authorized by the existing `user_roles.admin` allowlist.
- Client A: one `client_admin`, one `client_contributor`, and one `client_billing` user.
- Client B: a separate `client_admin`.
- Contractor: a member of the CH delivery team, assigned only to one Client A project.

Create two separate organizations and at least one project in each. Assign the contractor and Client A contributor only to the intended Client A project.

## Expected access results

| Test | Expected result |
|---|---|
| Anonymous user reads any delivery table | Denied |
| Client A reads Client B organization, project, tasks, notes, or files | No rows / denied |
| Client A client_admin reads Client A projects | Allowed |
| Client A client_contributor reads an assigned Client A project | Allowed |
| Client A client_contributor reads an unassigned Client A project | No rows |
| Contractor reads assigned Client A project | Allowed |
| Contractor reads unassigned Client A project or Client B | No rows |
| Client roles read owner_prep milestones/files or internal notes | No rows |
| Client task completion RPC targets a non-client action | Rejected |
| Client input RPC targets another project or closed request | Rejected |
| Client approval RPC targets a non-current file version | Rejected |
| Client approval RPC omits disclaimer acknowledgement | Rejected |
| Client billing user reads project scope or private files | No rows / denied |
| Client billing user calls billing-link function | Only active billing links for their organization |
| User attempts direct membership insert/update/delete | Denied |
| Non-owner attempts to create an organization or grant a role | Rejected |
| Client admin invites client_contributor or client_billing | Allowed |
| Client admin attempts to invite owner/team_member/contractor/client_admin | Rejected |
| Contractor uploads to an unassigned project | Denied |
| Upload uses a path for another project/file/version | Denied |
| Upload exceeds 25 MB or uses a MIME type outside the allowlist | Denied |
| File-version finalization runs before the object is uploaded | Rejected |
| File-version finalization receives a MIME type or size mismatch | Rejected |
| Assigned contractor finalizes the next version on an assigned project | Allowed |
| Contractor finalizes a version on an unassigned project | Rejected |
| Client requests signed URL for internal file or unregistered object path | Denied |
| New file version is uploaded while old review is pending | Old review becomes superseded |
| Client attempts to approve an old version after a new version exists | Rejected |
| New version receives no automatic approval | Must request review and approve the new version separately |

## Release gate

Do not invite external clients, upload customer files, or rely on this workspace for delivery until:
- the migration applies cleanly in staging;
- all isolation and negative-access tests pass;
- the client portal and internal workspace are implemented;
- file upload and signed-download flows validate actual object metadata server-side;
- generated Supabase types match the applied database;
- the project owner has reviewed privacy, retention, and client approval language.

A client approval is a recorded review decision for a particular file version. It is not an electronic signature or legal acceptance of a contract.
