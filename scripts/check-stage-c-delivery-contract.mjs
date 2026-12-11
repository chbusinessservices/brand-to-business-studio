import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const app = readFileSync("src/components/delivery/DeliveryApp.tsx", "utf8");

const required = [
  'db.rpc("is_ch_internal_staff", { uid: user.id })',
  'db.rpc("delivery_submit_client_input"',
  'db.rpc("delivery_complete_client_task"',
  'db.rpc("delivery_record_client_approval"',
  'db.rpc("delivery_get_client_billing_links"',
  '"delivery_register_file_version"',
  '"delivery_finalize_file_version_upload"',
  'db.rpc("delivery_create_review_request"',
  '.from("profiles")',
  'disabled={!version.uploaded_at}',
  'role === "contractor" && file.visibility === "client_review"',
  "pendingFileRecord",
  "fileVersion(file.id).length === 0",
  "targetFile.project_id !== projectId",
];

for (const contract of required) {
  assert.ok(app.includes(contract), `Missing Stage C contract: ${contract}`);
}

const forbidden = [
  'adminAccess',
  'db.rpc("submit_client_input"',
  'db.rpc("complete_client_task"',
  'db.rpc("record_client_approval"',
  'db.rpc("get_client_billing_links"',
  'db.rpc("finalize_delivery_file_version"',
  '.from("project_file_versions").insert(',
  '.from("project_review_requests").insert(',
  'placeholder="Assign existing member by user UUID"',
];

for (const legacy of forbidden) {
  assert.ok(!app.includes(legacy), `Legacy/incompatible UI contract remains: ${legacy}`);
}

const notesQuery = app.indexOf('.from("project_internal_notes")');
assert.ok(notesQuery > 0);
assert.ok(app.slice(Math.max(0, notesQuery - 180), notesQuery).includes("isChStaff"),
  "Internal-notes query must be gated by CH staff status.");

const auditQuery = app.indexOf('.from("delivery_audit_events")');
assert.ok(auditQuery > 0);
assert.ok(app.slice(Math.max(0, auditQuery - 180), auditQuery).includes("isChStaff"),
  "Audit query must be gated by CH staff status.");

assert.ok(app.includes("existing.arrayBuffer()") && app.includes("file.arrayBuffer()"),
  "Upload retry must compare the already-stored object with the selected file.");
assert.ok(app.includes("upsert: false"), "Storage uploads must continue to forbid overwrite.");

process.stdout.write("Stage C delivery UI contract checks passed.\\n");
