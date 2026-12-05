import { createClient } from "@supabase/supabase-js";

const url = process.env.API_URL || process.env.SUPABASE_URL;
const anonKey = process.env.ANON_KEY || process.env.SUPABASE_ANON_KEY;
const serviceKey = process.env.SERVICE_ROLE_KEY || process.env.SUPABASE_SERVICE_ROLE_KEY;
const password = process.env.LOCAL_TEST_PASSWORD;

if (!url || !anonKey || !serviceKey || !password || password.length < 12) {
  throw new Error(
    "Set API_URL, ANON_KEY, SERVICE_ROLE_KEY, and LOCAL_TEST_PASSWORD (12+ chars) from the LOCAL supabase status output."
  );
}
let apiHost = "";
try {
  apiHost = new URL(url).hostname;
} catch {
  throw new Error("API_URL must be a valid local Supabase URL.");
}
if (apiHost !== "127.0.0.1" && apiHost !== "localhost") {
  throw new Error("Safety stop: this script only runs against localhost / 127.0.0.1.");
}

const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
const anon = createClient(url, anonKey, { auth: { persistSession: false } });

const actors = [
  ["owner", "asset6-owner@example.test"],
  ["clientAdmin", "asset6-client-a-admin@example.test"],
  ["contributor", "asset6-client-a-contributor@example.test"],
  ["billing", "asset6-client-a-billing@example.test"],
  ["clientB", "asset6-client-b-admin@example.test"],
  ["contractor", "asset6-contractor@example.test"],
];

async function ensureUser(email) {
  const { data: listed, error: listError } = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
  if (listError) throw listError;
  const existing = listed.users.find((u) => u.email?.toLowerCase() === email);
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

const runTag = Date.now().toString(36);
const slugCH = "asset6-ch-internal-" + runTag;
const slugA = "asset6-client-a-" + runTag;
const slugB = "asset6-client-b-" + runTag;
const ids = {};
for (const [key, email] of actors) ids[key] = await ensureUser(email);

const { data: orgs, error: orgError } = await admin
  .from("organizations")
  .insert([
    { name: "CH Internal Test", slug: slugCH, is_ch_internal: true, created_by: ids.owner },
    { name: "Client A Test", slug: slugA, created_by: ids.owner },
    { name: "Client B Test", slug: slugB, created_by: ids.owner },
  ])
  .select("id, slug");
if (orgError) throw orgError;
const org = Object.fromEntries(orgs.map((o) => [o.slug, o.id]));
const memberships = [
  [org[slugCH], ids.owner, "owner"],
  [org[slugCH], ids.contractor, "contractor"],
  [org[slugA], ids.clientAdmin, "client_admin"],
  [org[slugA], ids.contributor, "client_contributor"],
  [org[slugA], ids.billing, "client_billing"],
  [org[slugA], ids.contractor, "contractor"],
  [org[slugB], ids.clientB, "client_admin"],
];
const { error: memberError } = await admin.from("organization_memberships").insert(
  memberships.map(([organization_id, user_id, role]) => ({ organization_id, user_id, role, invited_by: ids.owner }))
);
if (memberError) throw memberError;

const { data: projects, error: projectError } = await admin
  .from("projects")
  .insert([
    { organization_id: org[slugA], name: "Client A — Assigned Project", created_by: ids.owner, status: "in_progress" },
    { organization_id: org[slugA], name: "Client A — Unassigned Project", created_by: ids.owner, status: "onboarding" },
    { organization_id: org[slugB], name: "Client B — Private Project", created_by: ids.owner, status: "in_progress" },
  ])
  .select("id, name");
if (projectError) throw projectError;
const project = Object.fromEntries(projects.map((p) => [p.name, p.id]));
const a1 = project["Client A — Assigned Project"];
const a2 = project["Client A — Unassigned Project"];
const b1 = project["Client B — Private Project"];

const { error: assignmentError } = await admin.from("project_assignments").insert([
  { project_id: a1, user_id: ids.contributor, assigned_by: ids.owner },
  { project_id: a1, user_id: ids.contractor, assigned_by: ids.owner },
]);
if (assignmentError) throw assignmentError;

const { error: taskError } = await admin.from("project_tasks").insert([
  { project_id: a1, title: "Client-visible task", visibility: "client_review", is_client_action: true, created_by: ids.owner },
  { project_id: a1, title: "Internal preparation task", visibility: "owner_prep", is_client_action: false, created_by: ids.owner },
]);
if (taskError) throw taskError;

const { error: fileError } = await admin.from("project_files").insert([
  { project_id: a1, title: "Internal draft", visibility: "owner_prep", created_by: ids.owner },
]);
if (fileError) throw fileError;

const { error: noteError } = await admin.from("project_internal_notes").insert([
  { project_id: a1, author_id: ids.owner, body: "SYNTHETIC INTERNAL NOTE — never client-visible." },
]);
if (noteError) throw noteError;

const { error: billingError } = await admin.from("project_billing_links").insert([
  { project_id: a1, label: "Synthetic invoice", url: "https://example.test/invoice/asset6", created_by: ids.owner },
]);
if (billingError) throw billingError;

async function clientFor(actorKey) {
  const email = actors.find(([key]) => key === actorKey)[1];
  const client = createClient(url, anonKey, { auth: { persistSession: false } });
  const { error } = await client.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return client;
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
async function rows(client, table, column = "id") {
  const { data, error } = await client.from(table).select(column);
  if (error) throw error;
  return data || [];
}
async function expectProjectIds(actor, expected, label) {
  const client = await clientFor(actor);
  const got = (await rows(client, "projects")).map((r) => r.id).sort();
  const want = [...expected].sort();
  if (JSON.stringify(got) !== JSON.stringify(want)) {
    throw new Error("Expected project IDs " + want.join(",") + " but received " + got.join(","));
  }
}

const owner = await clientFor("owner");
const clientAdmin = await clientFor("clientAdmin");
const contributor = await clientFor("contributor");
const billing = await clientFor("billing");
const clientB = await clientFor("clientB");
const contractor = await clientFor("contractor");

await check("Client A admin sees both Client A projects only", () => expectProjectIds("clientAdmin", [a1, a2], "Client A admin isolation"));
await check("Client contributor sees assigned Client A project only", () => expectProjectIds("contributor", [a1], "Contributor assignment scope"));
await check("Contractor sees assigned Client A project only", () => expectProjectIds("contractor", [a1], "Contractor assignment scope"));
await check("Client B sees Client B project only", () => expectProjectIds("clientB", [b1], "Client B tenant isolation"));
await check("Billing-only user cannot read project rows", () => expectProjectIds("billing", [], "Billing-only project isolation"));
await check("Billing-only user cannot read organization records", async () => {
  const got = await rows(billing, "organizations");
  if (got.length) throw new Error("Billing-only organization data leaked");
});
await check("Billing-only user cannot read delivery tasks or files", async () => {
  const [tasks, files, notes] = await Promise.all([
    rows(billing, "project_tasks"),
    rows(billing, "project_files"),
    rows(billing, "project_internal_notes"),
  ]);
  if (tasks.length || files.length || notes.length) throw new Error("Billing-only delivery data leaked");
});

await check("Client A cannot read Client B organization", async () => {
  const got = await rows(clientAdmin, "organizations");
  if (got.some((r) => r.id === org[slugB])) throw new Error("Client B organization leaked");
});
await check("Client role cannot read internal notes", async () => {
  const got = await rows(clientAdmin, "project_internal_notes");
  if (got.length) throw new Error("Internal note leaked");
});
await check("Assigned contractor can read internal notes", async () => {
  const got = await rows(contractor, "project_internal_notes");
  if (got.length !== 1) throw new Error("Expected one internal note, got " + got.length);
});
await check("Client role cannot read owner-prep files", async () => {
  const got = await rows(clientAdmin, "project_files");
  if (got.length) throw new Error("Owner-prep file leaked");
});
await check("Billing-only user receives only their active billing links", async () => {
  const { data, error } = await billing.rpc("get_client_billing_links");
  if (error) throw error;
  if (data.length !== 1 || data[0].label !== "Synthetic invoice") throw new Error("Unexpected billing-link result");
  const returnedFields = Object.keys(data[0]).sort().join(",");
  if (returnedFields !== "id,label,status,url") throw new Error("Billing-only RPC exposed non-billing fields: " + returnedFields);
});
await check("Client admin cannot create a new organization", async () => {
  const { error } = await clientAdmin.rpc("create_client_organization", { p_name: "Unauthorized Org", p_slug: "must-not-exist" });
  if (!error) throw new Error("Unauthorized organization creation succeeded");
});
await check("Client admin cannot grant an internal owner role", async () => {
  const { error } = await clientAdmin.rpc("add_organization_member", {
    p_organization_id: org[slugA],
    p_user_id: ids.clientB,
    p_role: "owner",
  });
  if (!error) throw new Error("Unauthorized role grant succeeded");
});
await check("Client admin cannot directly insert memberships", async () => {
  const { error } = await clientAdmin.from("organization_memberships").insert({
    organization_id: org[slugA], user_id: ids.clientB, role: "client_contributor",
  });
  if (!error) throw new Error("Direct membership insert unexpectedly succeeded");
});
await check("Anonymous user cannot read delivery projects", async () => {
  const { data, error } = await anon.from("projects").select("id");
  if (!error && (data || []).length) throw new Error("Anonymous project data leaked");
  if (!error && (data || []).length === 0) return; // RLS may return no rows rather than a permission error.
});

console.log("\nSynthetic identities:");
for (const [key, email] of actors) console.log("  " + key + ": " + email);
console.log("Synthetic organization slugs: " + [slugA, slugB, slugCH].join(", "));
console.log("Passed checks: " + passed + "/16");
if (process.exitCode) process.exit(process.exitCode);
