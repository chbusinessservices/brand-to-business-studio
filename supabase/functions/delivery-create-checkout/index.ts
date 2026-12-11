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
  const stripeSecret = Deno.env.get("STRIPE_SECRET_KEY");
  const siteUrl = Deno.env.get("SITE_URL");

  if (!supabaseUrl || !anonKey || !serviceRoleKey || !stripeSecret || !siteUrl) {
    return json({ error: "Stripe checkout is not configured" }, 503);
  }

  let input: {
    project_id: string;
    label: string;
    amount_cents: number;
    currency?: string;
  };

  try {
    input = await request.json();
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Database RPC enforces CH staff, project existence, amount and currency.
  const { data: draft, error: draftError } = await userClient.rpc(
    "delivery_create_stripe_billing_draft",
    {
      p_project_id: input.project_id,
      p_label: input.label,
      p_amount_cents: input.amount_cents,
      p_currency: input.currency ?? "usd",
    },
  );

  if (draftError || !draft?.id) {
    return json({ error: draftError?.message ?? "Could not create billing draft" }, 403);
  }

  const params = new URLSearchParams();
  params.set("mode", "payment");
  params.set("success_url", `${siteUrl}/portal?payment=success`);
  params.set("cancel_url", `${siteUrl}/portal?payment=cancelled`);
  params.set("client_reference_id", draft.id);
  params.set("metadata[delivery_billing_link_id]", draft.id);
  params.set("line_items[0][quantity]", "1");
  params.set("line_items[0][price_data][currency]", draft.currency);
  params.set("line_items[0][price_data][unit_amount]", String(draft.amount_cents));
  params.set("line_items[0][price_data][product_data][name]", draft.label);

  const stripeResponse = await fetch("https://api.stripe.com/v1/checkout/sessions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${stripeSecret}`,
      "Content-Type": "application/x-www-form-urlencoded",
      "Idempotency-Key": `delivery-checkout-${draft.id}`,
    },
    body: params,
  });

  const stripeData = await stripeResponse.json();

  if (!stripeResponse.ok || !stripeData.id || !stripeData.url) {
    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false },
    });
    await admin.rpc("delivery_fail_stripe_checkout", {
      p_billing_link_id: draft.id,
    });
    return json(
      { error: stripeData.error?.message ?? "Stripe could not create checkout" },
      502,
    );
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false },
  });
  const { error: finalizeError } = await admin.rpc("delivery_finalize_stripe_checkout", {
    p_billing_link_id: draft.id,
    p_checkout_id: stripeData.id,
    p_checkout_url: stripeData.url,
  });

  if (finalizeError) {
    await admin.rpc("delivery_fail_stripe_checkout", {
      p_billing_link_id: draft.id,
    });
    return json(
      {
        error:
          "Stripe checkout was created but could not be linked to the billing record. Contact CH before retrying.",
      },
      502,
    );
  }

  return json({ billing_link_id: draft.id, checkout_url: stripeData.url });
});
