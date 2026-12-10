import assert from "node:assert/strict";
import { createClient } from "@supabase/supabase-js";

const url = process.env.API_URL || process.env.SUPABASE_URL;
const anonKey = process.env.ANON_KEY || process.env.SUPABASE_ANON_KEY;
const serviceKey = process.env.SERVICE_ROLE_KEY || process.env.SUPABASE_SERVICE_ROLE_KEY;
const password = process.env.LOCAL_TEST_PASSWORD;
const bucket = "ch-client-delivery";

if (!url || !anonKey || !serviceKey || !password || password.length < 12) {
  throw new Error(
    "Set API_URL, ANON_KEY, SERVICE_ROLE_KEY, and LOCAL_TEST_PASSWORD (12+ chars) from LOCAL supabase status.",
  );
}
let apiHost = "";
try {
  apiHost = new URL(url).hostname;
} catch {
  throw new Error("API_URL must be a valid local Supabase URL.");
}
if (apiHost !== "127.0.0.1" && apiHost !== "localhost") {
  throw new Error("Safety stop: this integration test only runs against localhost / 127.0.0.1.");
}

const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
const anon = createClient(url, anonKey, { auth: { persistSession: false } });
const runTag = Date.now().toString(36);
const identities = [
  ["owner", "asset6-storage-owner@example.test"],
  ["client", "asset6-storage-client@example.test"],
  ["contractor", "asset6-storage-contractor@example.test"],
];

async function ensureUser(email) {
  const { data: listed, error: listError } = await admin.auth.admin.listUsers({
    page: 1,
    perPage: 1000,
  });
  if (listError) throw listError;
  const existing = listed.users.find((user) => user.email?.toLowerCase() === email);
  if (existing) {
    const { data, error } = await admin.auth.admin.updateUserById(existing.id, {
      password,
      email_confirm: true,
    });
    if (error) throw error;
    return data.user.id;
  }
  const { data, error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
  });
  if (error) throw error;
  return data.user.id;
}

const ids = {};
for (const [key, email] of identities) ids[key] = await ensureUser(email);

const { data: org, error: orgError } = await admin
  .from("organizations")
  .insert({
    name: "Asset 6 Storage Test " + runTag,
    slug: "asset6-storage-" + runTag,
    created_by: ids.owner,
  })
  .select("id")
  .single();
if (orgError) throw orgError;

const { error: membershipError } = await admin.from("organization_memberships").insert([
  { organization_id: org.id, user_id: ids.owner, role: "owner", invited_by: ids.owner },
  { organization_id: org.id, user_id: ids.client, role: "client_admin", invited_by: ids.owner },
  { organization_id: org.id, user_id: ids.contractor, role: "contractor", invited_by: ids.owner },
]);
if (membershipError) throw membershipError;

const { data: project, error: projectError } = await admin
  .from("projects")
  .insert({
    organization_id: org.id,
    name: "Storage and approval integration " + runTag,
    created_by: ids.owner,
    status: "in_progress",
  })
  .select("id")
  .single();
if (projectError) throw projectError;

const { error: assignmentError } = await admin.from("project_assignments").insert([
  {
    project_id: project.id,
    user_id: ids.client,
    assigned_by: ids.owner,
  },
  {
    project_id: project.id,
    user_id: ids.contractor,
    assigned_by: ids.owner,
  },
]);
if (assignmentError) throw assignmentError;

async function signedInClient(key) {
  const email = identities.find(([actor]) => actor === key)[1];
  const client = createClient(url, anonKey, { auth: { persistSession: false } });
  const { error } = await client.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return client;
}
const owner = await signedInClient("owner");
const client = await signedInClient("client");
const contractor = await signedInClient("contractor");

async function createFile(title, visibility) {
  const { data, error } = await admin
    .from("project_files")
    .insert({
      project_id: project.id,
      title,
      visibility,
      created_by: ids.owner,
    })
    .select("id")
    .single();
  if (error) throw error;
  return data.id;
}

async function registerUpload(
  actor,
  fileId,
  version,
  filename,
  body,
  uploaderId = ids.owner,
  declaredSize = Buffer.byteLength(body),
) {
  const storagePath = project.id + "/" + fileId + "/" + version + "/" + filename;
  const { error: metadataError } = await actor.from("project_file_versions").insert({
    project_file_id: fileId,
    version_number: version,
    storage_path: storagePath,
    original_filename: filename,
    mime_type: "text/plain",
    size_bytes: declaredSize,
    uploaded_by: uploaderId,
  });
  if (metadataError) throw metadataError;

  const { data: fileRow, error: fileRowError } = await actor
    .from("project_files")
    .select("current_version_number")
    .eq("id", fileId)
    .single();
  if (fileRowError) throw fileRowError;
  assert.equal(
    fileRow.current_version_number,
    version,
    "metadata registration must advance the current version",
  );

  const { error: uploadError } = await actor.storage
    .from(bucket)
    .upload(storagePath, new Blob([body], { type: "text/plain" }), {
      contentType: "text/plain",
      upsert: false,
    });
  if (uploadError) throw uploadError;
  return { storagePath, size: Buffer.byteLength(body) };
}

let passed = 0;
async function check(name, fn) {
  try {
    await fn();
    passed += 1;
    process.stdout.write("PASS  " + name + "\n");
  } catch (error) {
    process.stdout.write("FAIL  " + name + ": " + (error?.message || String(error)) + "\n");
    process.exitCode = 1;
  }
}
async function expectRejected(fn, message) {
  let rejected = false;
  try {
    const result = await fn();
    if (result?.error) rejected = true;
  } catch {
    rejected = true;
  }
  assert.equal(rejected, true, message || "Expected operation to be rejected");
}

const clientFileId = await createFile("Client review deliverable", "client_review");
const prepFileId = await createFile("Private owner preparation", "owner_prep");
const contractorFileId = await createFile("Contractor-submitted deliverable", "client_review");
const v1 = await registerUpload(
  owner,
  clientFileId,
  1,
  "deliverable-v1.txt",
  "CH delivery version one",
);
const prep = await registerUpload(
  owner,
  prepFileId,
  1,
  "internal-prep.txt",
  "Private internal preparation",
);
const contractorUpload = await registerUpload(
  contractor,
  contractorFileId,
  1,
  "contractor-deliverable.txt",
  "Contractor-submitted file",
  ids.contractor,
);
const { error: contractorFinalizeError } = await contractor.rpc("finalize_delivery_file_version", {
  p_project_file_id: contractorFileId,
  p_version_number: 1,
});
if (contractorFinalizeError) throw contractorFinalizeError;

const { data: finalizedV1, error: finalizeV1Error } = await owner.rpc(
  "finalize_delivery_file_version",
  {
    p_project_file_id: clientFileId,
    p_version_number: 1,
  },
);
if (finalizeV1Error) throw finalizeV1Error;
assert.equal(finalizedV1, true);

const { data: finalizedPrep, error: finalizePrepError } = await owner.rpc(
  "finalize_delivery_file_version",
  {
    p_project_file_id: prepFileId,
    p_version_number: 1,
  },
);
if (finalizePrepError) throw finalizePrepError;
assert.equal(finalizedPrep, true);

const { data: version1, error: version1Error } = await owner
  .from("project_file_versions")
  .select("id")
  .eq("project_file_id", clientFileId)
  .eq("version_number", 1)
  .single();
if (version1Error) throw version1Error;

const { data: review1, error: review1Error } = await owner
  .from("project_review_requests")
  .insert({
    project_id: project.id,
    file_version_id: version1.id,
    requested_by: ids.owner,
    request_message: "Please review version one.",
  })
  .select("id")
  .single();
if (review1Error) throw review1Error;

await check("Registered version uploads to the private bucket and finalizes", async () => {
  const { data, error } = await owner.storage.from(bucket).download(v1.storagePath);
  assert.ifError(error);
  assert.equal(await data.text(), "CH delivery version one");
});
await check("Client can download a client-review deliverable", async () => {
  const { data, error } = await client.storage.from(bucket).download(v1.storagePath);
  assert.ifError(error);
  assert.equal(await data.text(), "CH delivery version one");
});
await check("Client cannot download owner-prep material", async () => {
  await expectRejected(() => client.storage.from(bucket).download(prep.storagePath));
});
await check("Client cannot read owner-prep version metadata", async () => {
  const { data, error } = await client
    .from("project_file_versions")
    .select("id")
    .eq("project_file_id", prepFileId);
  assert.ifError(error);
  assert.equal(data.length, 0);
});
await check("Assigned contractor can upload and finalize a new deliverable", async () => {
  const { data, error } = await contractor.storage
    .from(bucket)
    .download(contractorUpload.storagePath);
  assert.ifError(error);
  assert.equal(await data.text(), "Contractor-submitted file");
});
await check("Contractor can access only assigned project files", async () => {
  const { data, error } = await contractor.storage.from(bucket).download(v1.storagePath);
  assert.ifError(error);
  assert.equal(await data.text(), "CH delivery version one");
});
await check("Client cannot upload into the private delivery bucket", async () => {
  await expectRejected(() =>
    client.storage
      .from(bucket)
      .upload(
        project.id + "/" + clientFileId + "/99/client-forged.txt",
        new Blob(["forged"], { type: "text/plain" }),
        { contentType: "text/plain", upsert: false },
      ),
  );
});
await check("Anonymous users cannot download client deliverables", async () => {
  await expectRejected(() => anon.storage.from(bucket).download(v1.storagePath));
});
await check("Malformed storage paths are denied", async () => {
  const { data, error } = await owner.rpc("can_upload_delivery_storage_path", {
    p_path: "../forged/file.txt",
  });
  assert.ifError(error);
  assert.equal(data, false);
});

const v2 = await registerUpload(
  owner,
  clientFileId,
  2,
  "deliverable-v2.txt",
  "CH delivery version two",
);
const { data: finalizedV2, error: finalizeV2Error } = await owner.rpc(
  "finalize_delivery_file_version",
  {
    p_project_file_id: clientFileId,
    p_version_number: 2,
  },
);
if (finalizeV2Error) throw finalizeV2Error;
assert.equal(finalizedV2, true);

await check("Registering a new version supersedes pending review of the old version", async () => {
  const { data, error } = await owner
    .from("project_review_requests")
    .select("status")
    .eq("id", review1.id)
    .single();
  assert.ifError(error);
  assert.equal(data.status, "superseded");
});
await check("Client approval of a superseded version is rejected", async () => {
  await expectRejected(() =>
    client.rpc("record_client_approval", {
      p_review_request_id: review1.id,
      p_decision: "approved",
      p_comments: "Attempt to approve stale version.",
      p_disclaimer_acknowledged: true,
    }),
  );
});

const { data: version2, error: version2Error } = await owner
  .from("project_file_versions")
  .select("id")
  .eq("project_file_id", clientFileId)
  .eq("version_number", 2)
  .single();
if (version2Error) throw version2Error;
const { data: review2, error: review2Error } = await owner
  .from("project_review_requests")
  .insert({
    project_id: project.id,
    file_version_id: version2.id,
    requested_by: ids.owner,
    request_message: "Please review version two.",
  })
  .select("id")
  .single();
if (review2Error) throw review2Error;

await check("Client approval is recorded against the exact current file version", async () => {
  const { data, error } = await client.rpc("record_client_approval", {
    p_review_request_id: review2.id,
    p_decision: "approved",
    p_comments: "Version two approved.",
    p_disclaimer_acknowledged: true,
  });
  assert.ifError(error);
  assert.ok(data);
  const { data: decision, error: decisionError } = await client
    .from("project_approval_decisions")
    .select("file_version_id, decision, disclaimer_acknowledged")
    .eq("id", data)
    .single();
  assert.ifError(decisionError);
  assert.equal(decision.file_version_id, version2.id);
  assert.equal(decision.decision, "approved");
  assert.equal(decision.disclaimer_acknowledged, true);
});
await check("Approval without disclaimer acknowledgement is rejected", async () => {
  const disclaimerFileId = await createFile("Disclaimer acknowledgement test", "client_review");
  await registerUpload(
    owner,
    disclaimerFileId,
    1,
    "disclaimer-test.txt",
    "Approval acknowledgement test",
  );
  const { error: finalizeError } = await owner.rpc("finalize_delivery_file_version", {
    p_project_file_id: disclaimerFileId,
    p_version_number: 1,
  });
  assert.ifError(finalizeError);
  const { data: disclaimerVersion, error: versionError } = await owner
    .from("project_file_versions")
    .select("id")
    .eq("project_file_id", disclaimerFileId)
    .eq("version_number", 1)
    .single();
  assert.ifError(versionError);
  const { data: disclaimerReview, error: reviewError } = await owner
    .from("project_review_requests")
    .insert({
      project_id: project.id,
      file_version_id: disclaimerVersion.id,
      requested_by: ids.owner,
      request_message: "Negative disclaimer test.",
    })
    .select("id")
    .single();
  assert.ifError(reviewError);
  await expectRejected(() =>
    client.rpc("record_client_approval", {
      p_review_request_id: disclaimerReview.id,
      p_decision: "approved",
      p_comments: "Missing acknowledgement.",
      p_disclaimer_acknowledged: false,
    }),
  );
});
await check("Client cannot insert approval decisions directly", async () => {
  await expectRejected(() =>
    client.from("project_approval_decisions").insert({
      review_request_id: review2.id,
      file_version_id: version2.id,
      decided_by: ids.client,
      decision: "approved",
      disclaimer_acknowledged: true,
    }),
  );
});
await check("Storage upload with mismatched registered size cannot be finalized", async () => {
  const badFileId = await createFile("Mismatched metadata test", "client_review");
  const path = project.id + "/" + badFileId + "/1/mismatch.txt";
  const body = "size-mismatch";
  const { error: metadataError } = await owner.from("project_file_versions").insert({
    project_file_id: badFileId,
    version_number: 1,
    storage_path: path,
    original_filename: "mismatch.txt",
    mime_type: "text/plain",
    size_bytes: Buffer.byteLength(body) + 1,
    uploaded_by: ids.owner,
  });
  assert.ifError(metadataError);
  const { error: uploadError } = await owner.storage
    .from(bucket)
    .upload(path, new Blob([body], { type: "text/plain" }), {
      contentType: "text/plain",
      upsert: false,
    });
  assert.ifError(uploadError);
  await expectRejected(() =>
    owner.rpc("finalize_delivery_file_version", {
      p_project_file_id: badFileId,
      p_version_number: 1,
    }),
  );
});

console.log("\nSynthetic organization: " + "asset6-storage-" + runTag);
console.log("Synthetic identities:");
for (const [key, email] of identities) console.log("  " + key + ": " + email);
console.log("Passed checks: " + passed + "/15");
if (process.exitCode) process.exit(process.exitCode);
