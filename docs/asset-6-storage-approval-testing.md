# Asset 6 — Local Storage and Approval Integration Tests

These tests exercise the real local Supabase Storage API and the version-specific approval RPCs. They create synthetic local users and rows. They must never run against a hosted project.

## Safety requirements

- Start the local Supabase stack first.
- The script has a hard localhost / 127.0.0.1 URL guard.
- Use only keys from `npx supabase status -o env` for the local stack.
- Never paste a hosted project URL or hosted service-role key into this script.
- Test users, organizations, projects, files, and storage objects are synthetic and are not automatically cleaned up. Repeated runs create uniquely named organizations.

## Apply pending local migrations

From the repository root:

```bash
npx supabase start
npx supabase migration up --local
npx supabase status -o env
```

Confirm the displayed API URL is localhost / 127.0.0.1. Export or copy these values into the terminal session:

- `API_URL`
- `ANON_KEY`
- `SERVICE_ROLE_KEY`

Set a local-only password with at least 12 characters:

```bash
export LOCAL_TEST_PASSWORD='use-a-local-only-password-12+'
```

Then run:

```bash
npm run test:delivery:storage
```

The command is also available directly:

```bash
node scripts/local-delivery-storage-approval-smoke.mjs
```

## What the integration suite checks

The suite reports 15 checks:

1. A registered file version uploads to the private bucket and finalizes.
2. A client can download a `client_review` deliverable.
3. A client cannot download `owner_prep` material.
4. A client cannot read owner-prep version metadata.
5. An assigned contractor can upload and finalize a deliverable.
6. An assigned contractor can access the project's client-review file.
7. A client cannot upload into the private delivery bucket.
8. An anonymous user cannot download a client deliverable.
9. Malformed storage paths are denied by the upload-path policy helper.
10. Registering a new version supersedes a pending review of the old version.
11. A client cannot approve a superseded version.
12. A valid client approval is stored against the exact current file-version ID.
13. Approval without the required disclaimer acknowledgement is rejected.
14. A client cannot insert approval decisions directly.
15. A file whose registered size differs from the actual Storage object cannot be finalized.

## Important implementation correction

The `project_file_versions` BEFORE INSERT trigger advances `project_files.current_version_number` as soon as version metadata is registered. The original Storage upload policy checked for `current_version_number + 1`, which rejected the legitimate upload immediately after metadata registration. Migration `20261204200000_fix_delivery_storage_upload_policy.sql` corrects the policy to require the already-registered current version and metadata uploaded by the authenticated actor.

## Release gate

A successful run is necessary, but not sufficient, for client readiness. After this suite passes, still run:

```bash
npm ci
npm run lint
npm run test
npm run build
```

Do not invite real clients or upload real client documents until these local checks, the application checks, a staging verification, and the security review are complete.
