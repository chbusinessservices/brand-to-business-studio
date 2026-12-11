import { createClient } from "npm:@supabase/supabase-js@2.49.1";

type StripeEvent = {
  id: string;
  type: string;
  created?: number;
  data?: {
    object?: Record<string, unknown>;
  };
};

const encoder = new TextEncoder();

const toHex = (bytes: Uint8Array) =>
  Array.from(bytes)
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");

async function verifyStripeSignature(
  payload: string,
  header: string,
  secret: string,
): Promise<boolean> {
  const parts = header.split(",").map((part) => part.split("=", 2));
  const timestamp = parts.find(([key]) => key === "t")?.[1];
  const signatures = parts.filter(([key]) => key === "v1").map(([, value]) => value);

  if (
    !timestamp ||
    !signatures.length ||
    Math.abs(Date.now() / 1000 - Number(timestamp)) > 300
  ) {
    return false;
  }

  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signed = await crypto.subtle.sign(
    "HMAC",
    key,
    encoder.encode(`${timestamp}.${payload}`),
  );
  const expected = toHex(new Uint8Array(signed));

  return signatures.some((candidate) => {
    if (candidate.length !== expected.length) return false;
    let difference = 0;
    for (let index = 0; index < expected.length; index += 1) {
      difference |= candidate.charCodeAt(index) ^ expected.charCodeAt(index);
    }
    return difference === 0;
  });
}

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  const secret = Deno.env.get("STRIPE_WEBHOOK_SECRET");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  if (!secret || !supabaseUrl || !serviceRoleKey) {
    return new Response("Webhook is not configured", { status: 503 });
  }

  const signature = request.headers.get("stripe-signature");
  const rawBody = await request.text();

  if (!signature || !(await verifyStripeSignature(rawBody, signature, secret))) {
    return new Response("Invalid Stripe signature", { status: 400 });
  }

  let event: StripeEvent;
  try {
    const parsed: unknown = JSON.parse(rawBody);
    if (!parsed || typeof parsed !== "object") {
      return new Response("Invalid event body", { status: 400 });
    }
    event = parsed as StripeEvent;
  } catch {
    return new Response("Invalid event body", { status: 400 });
  }

  const supportedEvents = new Set([
    "checkout.session.completed",
    "checkout.session.async_payment_succeeded",
    "checkout.session.expired",
  ]);

  if (!supportedEvents.has(event.type)) {
    return new Response(JSON.stringify({ received: true, ignored: true }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  }

  const session = event.data?.object ?? {};
  const metadata =
    session.metadata && typeof session.metadata === "object"
      ? (session.metadata as Record<string, unknown>)
      : {};
  const billingLinkId = metadata.delivery_billing_link_id ?? session.client_reference_id;

  if (typeof billingLinkId !== "string" || !/^[0-9a-f-]{36}$/i.test(billingLinkId)) {
    return new Response("Billing link reference missing", { status: 400 });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await admin.rpc("delivery_reconcile_stripe_event", {
    p_event_id: event.id,
    p_event_type: event.type,
    p_billing_link_id: billingLinkId,
    p_checkout_id: typeof session.id === "string" ? session.id : null,
    p_payment_intent_id:
      typeof session.payment_intent === "string" ? session.payment_intent : null,
    p_amount_cents: typeof session.amount_total === "number" ? session.amount_total : null,
    p_currency: typeof session.currency === "string" ? session.currency : null,
    p_payment_status:
      typeof session.payment_status === "string" ? session.payment_status : null,
    p_payload: {
      id: event.id,
      type: event.type,
      created: event.created,
      checkout_id: session.id,
      payment_status: session.payment_status,
      amount_total: session.amount_total,
      currency: session.currency,
    },
  });

  if (error) {
    return new Response(JSON.stringify({ error: error.message }), { status: 500 });
  }

  return new Response(JSON.stringify({ received: true, processed: data }), {
    status: 200,
    headers: { "Content-Type": "application/json" },
  });
});
