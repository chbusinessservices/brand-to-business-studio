# Roadmap
## Launch-readiness audit (phase one)
- [x] Website tests (layouts, nav, logos, links, booking, form, storage, failure, placeholders, copy, privacy)
- [x] Security tests (anon read, unauthorized dashboard, self-escalation, secrets, backend authz)
- [x] Fix failures
- [x] Remove TEST records
- [x] Publish to lovable.app URL
- [ ] Connect chbusinessservices.pro — blocked: workspace needs a paid plan; owner must remove Netlify site binding + wildcard CNAME first

## Phase two: client delivery (Asset 6)
- [x] Design six organization roles and deny-by-default tenant/project access model
- [x] Add initial Postgres migration for organizations, memberships, projects, assignments, milestones, tasks, input requests, files+versions, reviews, approvals, billing links, internal notes, and audit events
- [x] Add private storage bucket, MIME/size restrictions, and project/file-scoped storage policies
- [x] Initial internal workspace interface (client organizations, projects, milestones, tasks, input requests, files+versions, review requests, approvals, internal notes, audit activity)
- [x] Initial client portal interface (project objective, scope/exclusions, milestones, client actions, input responses, client-visible files, version approvals, billing links, handover summary)
- [ ] Complete invitation workflow (current UI adds already-registered Supabase users by user ID; no invitation email is sent yet)
- [x] Add narrow server-side file-version finalization RPC; verify uploaded object MIME type and size before advancing the current version
- [ ] Complete upload failure cleanup and staging validation; browser uploads and short-lived signed-download creation still require end-to-end testing
- [ ] Add signed-download server workflow and billing-provider integration / payment reconciliation
- [ ] Generate and verify Supabase types against the applied migration (delivery UI currently uses a narrow untyped Supabase boundary until schema is applied)
- [ ] Apply migration in staging and test: 2 clients + 1 contractor isolation, no internal notes, no self-elevation, unauthorized files fail; stop and report

See [Asset 6 — Client Delivery System](docs/asset-6-client-delivery.md) for the role matrix, workflow, and release gates.

Interface routes: `/workspace` (internal) and `/portal` (client), both behind the authenticated route guard.

## Visitor assistant
- [x] Server endpoint for three guide roles with private instructions, limits, allowed sites
- [x] Question panel on home page with summary hand-off to inquiry form; privacy page updated

## Preview typecheck repair
- [x] Resolve reported imports, duplicate metadata, environment access, and undefined-data errors
- [x] Run the full typecheck and verify the affected pages
