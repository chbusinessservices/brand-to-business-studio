import { createClient } from "npm:@supabase/supabase-js@2.49.1";

const corsHeaders = {
  "Access-Control-Allow-Origin":
    Deno.env.get("DELIVERY_ALLOWED_ORIGIN") ?? "https://chbusinessservices.pro",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json({ error: "Authentication required" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ error: "Download service is not configured" }, 503);
  }

  let input: { version_id: string };
  try {
    input = await request.json();
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }
  if (!input.version_id) return json({ error: "File version is required" }, 400);

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // RLS on project_file_versions is the authorization gate. Owner-prep,
  // unrelated-client, and unassigned-project versions return no row.
  const { data: version, error: versionError } = await userClient
    .from("project_file_versions")
    .select("storage_path")
    .eq("id", input.version_id)
    .maybeSingle();

  if (versionError || !version?.storage_path) {
    return json({ error: "File version not found or access denied" }, 404);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: signed, error: signedError } = await admin.storage
    .from("ch-client-delivery")
    .createSignedUrl(version.storage_path, 60);

  if (signedError || !signed?.signedUrl) {
    return json({ error: "Could not create a secure download link" }, 502);
  }

  return json({ signed_url: signed.signedUrl, expires_in: 60 });
});
