# CH AI Command Center — MVP

## Configuration
- Host: existing CH internal workspace
- Route: `/command-center`
- Access: authenticated workspace users only; route uses the existing `loadRouteAccess` gate.
- Interface: dashboard + CSS-perspective virtual office view
- Autonomy: internal work planning only; external actions remain founder-approved.
- Incremental spend: $0. No new packages, paid APIs, model credentials, or external automation services.

## MVP capabilities
- Six department directory: Development, Marketing, Sales, Customer Success, Strategy & Growth, Operations.
- Founder task queue: create, assign, change status, remove.
- Approval queue: tasks marked "Needs approval" appear for explicit approve/decline.
- Dashboard metrics and department workload counts.
- 3D-style office/floor view using CSS perspective and grid styling.
- Task data is stored in this browser's local storage under `ch-command-center:mvp:v1`.

## Important limitations
- The MVP does not execute AI agents or connect ChatGPT, Codex, Claude Code, email, social accounts, GitHub write operations, or client systems.
- Local storage is device/browser-specific and is not shared across team members.
- No Supabase schema or RLS policies are changed in this MVP. A later persistence phase should add dedicated tables and policies in the existing Asset 6 staging project only after access rules are reviewed.
- No production deploy is performed by this change.

## Next implementation stages
1. Add reviewed, organization-scoped Supabase persistence and audit events in Asset 6 staging.
2. Add agent runtime adapters using existing authorized model access, with usage limits and no paid calls by default.
3. Add explicit approval records and server-side authorization for external actions.
4. Add real-time office presence and execution telemetry only after live agents exist.
