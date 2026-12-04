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
- [ ] Internal workspace screens (leads, clients, projects, milestones, tasks, input requests, files+versions, reviews, approvals, internal notes, audit log)
- [ ] Client portal screens (objective, scope/exclusions, contact, phases, milestones, actions, review files, version approvals, deliverables, billing links, handoff)
- [ ] Server-side project creation, member invitation, validated upload, signed-download, and billing-link management flows
- [ ] Generate and verify Supabase types against the applied migration
- [ ] Apply migration in staging and test: 2 clients + 1 contractor isolation, no internal notes, no self-elevation, unauthorized files fail; stop and report

See [Asset 6 — Client Delivery System](docs/asset-6-client-delivery.md) for the role matrix, workflow, and release gates.

## Visitor assistant
- [x] Server endpoint for three guide roles with private instructions, limits, allowed sites
- [x] Question panel on home page with summary hand-off to inquiry form; privacy page updated
