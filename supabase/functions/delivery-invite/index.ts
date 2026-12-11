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
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return json({ error: "Authentication required" }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const resendKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("DELIVERY_INVITE_FROM");
  const siteUrl = Deno.env.get("SITE_URL");

  if (!supabaseUrl || !anonKey || !serviceRoleKey || !resendKey || !from || !siteUrl) {
    return json({ error: "Invitation service is not configured" }, 503);
  }

  let input: {
    organization_id: string;
    client_id?: string | null;
    project_id?: string | null;
    email: string;
    role: string;
    expires_in_days?: number;
  };
  try {
    input = await request.json();
  } catch {
    return json({ error: "Invalid JSON request" }, 400);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // This RPC independently checks auth.uid() against CH staff authorization.
  const { data: invitationRows, error: createError } = await userClient.rpc(
    "delivery_create_invitation",
    {
      p_organization_id: input.organization_id,
      p_client_id: input.client_id ?? null,
      p_project_id: input.project_id ?? null,
      p_email: input.email,
      p_role: input.role,
      p_expires_in_days: input.expires_in_days ?? 7,
    },
  );

  if (createError || !invitationRows?.length) {
    return json({ error: createError?.message ?? "Invitation could not be created" }, 403);
  }

  const invitation = invitationRows[0];
  const redirectTo = new URL("/invite/accept", siteUrl);
  redirectTo.searchParams.set("token", invitation.invitation_token);

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // New users receive an invite action link. Existing users receive a magic
  // link; both land on the same token-bound invitation acceptance screen.
  let generated = await admin.auth.admin.generateLink({
    type: "invite",
    email: invitation.invited_email,
    options: { redirectTo: redirectTo.toString() },
  });

  if (generated.error) {
    generated = await admin.auth.admin.generateLink({
      type: "magiclink",
      email: invitation.invited_email,
      options: { redirectTo: redirectTo.toString() },
    });
  }

  if (generated.error || !generated.data.properties?.action_link) {
    await userClient.rpc("delivery_revoke_invitation", {
      p_invitation_id: invitation.invitation_id,
    });
    return json({ error: "Could not generate a secure sign-in link for this email" }, 502);
  }

  const message = {
    from,
    to: [invitation.invited_email],
    subject: "You have been invited to CH Client Delivery",
    html: `
      <div style="font-family:Arial,sans-serif;max-width:560px;margin:0 auto;color:#202124">
        <h2>You're invited to CH Client Delivery</h2>
        <p>You've been invited to access a CH Business Services delivery workspace.</p>
        <p><a href="${generated.data.properties.action_link}" style="display:inline-block;padding:12px 18px;background:#171717;color:#fff;text-decoration:none">Accept invitation</a></p>
        <p>This invitation expires in ${input.expires_in_days ?? 7} days and can only be accepted by the invited email address.</p>
        <p style="font-size:12px;color:#666">If you weren't expecting this invitation, you can ignore this message.</p>
      </div>`,
  };

  const sent = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${resendKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(message),
  });

  if (!sent.ok) {
    await userClient.rpc("delivery_revoke_invitation", {
      p_invitation_id: invitation.invitation_id,
    });
    return json({ error: "Invitation email could not be delivered" }, 502);
  }

  return json({ invitation_id: invitation.invitation_id, email: invitation.invited_email });
});
