-- Asset 6 Stage E: provider-neutral billing ledger with an optional Stripe adapter.
-- Payment state is changed only by the authenticated server-side webhook RPC.
-- Browser redirects and client-side callbacks never mark an invoice paid.

BEGIN;

ALTER TABLE public.project_billing_links
  ALTER COLUMN url DROP NOT NULL,
  ADD COLUMN provider text NOT NULL DEFAULT 'external'
    CHECK (provider IN ('external','stripe')),
  ADD COLUMN amount_cents bigint
    CHECK (amount_cents IS NULL OR amount_cents > 0),
  ADD COLUMN currency text
    CHECK (currency IS NULL OR currency ~ '^[a-z]{3}$'),
  ADD COLUMN provider_checkout_id text,
  ADD COLUMN provider_payment_intent_id text,
  ADD COLUMN paid_at timestamptz,
  ADD CONSTRAINT project_billing_links_provider_checkout_unique UNIQUE (provider, provider_checkout_id);

CREATE TABLE public.project_billing_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider text NOT NULL,
  provider_event_id text NOT NULL,
  event_type text NOT NULL,
  billing_link_id uuid REFERENCES public.project_billing_links(id) ON DELETE SET NULL,
  amount_cents bigint,
  currency text,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  received_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  processing_error text,
  UNIQUE (provider, provider_event_id)
);

CREATE INDEX project_billing_events_link_idx
ON public.project_billing_events(billing_link_id, received_at DESC);

ALTER TABLE public.project_billing_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.project_billing_events FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.project_billing_events TO service_role;

CREATE OR REPLACE FUNCTION public.delivery_create_stripe_billing_draft(
  p_project_id uuid,
  p_label text,
  p_amount_cents bigint,
  p_currency text DEFAULT 'usd'
)
RETURNS public.project_billing_links
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_link public.project_billing_links;
  v_currency text := lower(trim(coalesce(p_currency,'')));
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may create a Stripe checkout';
  END IF;
  IF length(trim(coalesce(p_label,''))) NOT BETWEEN 1 AND 120
     OR p_amount_cents NOT BETWEEN 50 AND 100000000
     OR v_currency !~ '^[a-z]{3}$' THEN
    RAISE EXCEPTION 'Billing label, amount, or currency is invalid';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.projects WHERE id=p_project_id) THEN
    RAISE EXCEPTION 'Project not found';
  END IF;

  INSERT INTO public.project_billing_links (
    project_id,label,url,status,created_by,provider,amount_cents,currency
  ) VALUES (
    p_project_id,trim(p_label),NULL,'active',auth.uid(),'stripe',p_amount_cents,v_currency
  )
  RETURNING * INTO v_link;

  RETURN v_link;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_finalize_stripe_checkout(
  p_billing_link_id uuid,
  p_checkout_id text,
  p_checkout_url text
)
RETURNS public.project_billing_links
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_link public.project_billing_links;
BEGIN
  IF auth.role() <> 'service_role' THEN
    RAISE EXCEPTION 'Service role required';
  END IF;
  IF p_checkout_id IS NULL OR length(p_checkout_id) > 255
     OR p_checkout_url !~ '^https://checkout\.stripe\.com/' THEN
    RAISE EXCEPTION 'Stripe checkout reference or URL is invalid';
  END IF;

  UPDATE public.project_billing_links
  SET provider_checkout_id=p_checkout_id, url=p_checkout_url
  WHERE id=p_billing_link_id AND provider='stripe' AND provider_checkout_id IS NULL
  RETURNING * INTO v_link;

  IF NOT FOUND THEN RAISE EXCEPTION 'Stripe billing draft not found or already finalized'; END IF;
  RETURN v_link;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_fail_stripe_checkout(p_billing_link_id uuid)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF auth.role() <> 'service_role' THEN RAISE EXCEPTION 'Service role required'; END IF;
  UPDATE public.project_billing_links
  SET status='void'
  WHERE id=p_billing_link_id AND provider='stripe' AND provider_checkout_id IS NULL;
  RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_reconcile_stripe_event(
  p_event_id text,
  p_event_type text,
  p_billing_link_id uuid,
  p_checkout_id text,
  p_payment_intent_id text,
  p_amount_cents bigint,
  p_currency text,
  p_payment_status text,
  p_payload jsonb
)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_event_id uuid;
  v_link public.project_billing_links;
BEGIN
  IF auth.role() <> 'service_role' THEN RAISE EXCEPTION 'Service role required'; END IF;
  IF coalesce(p_event_id,'') = '' OR coalesce(p_event_type,'') = '' THEN
    RAISE EXCEPTION 'Stripe event identity is required';
  END IF;

  INSERT INTO public.project_billing_events (
    provider,provider_event_id,event_type,billing_link_id,
    amount_cents,currency,payload
  ) VALUES (
    'stripe',p_event_id,p_event_type,p_billing_link_id,
    p_amount_cents,lower(p_currency),coalesce(p_payload,'{}'::jsonb)
  )
  ON CONFLICT (provider,provider_event_id) DO NOTHING
  RETURNING id INTO v_event_id;

  IF v_event_id IS NULL THEN RETURN false; END IF;

  SELECT * INTO v_link
  FROM public.project_billing_links
  WHERE id=p_billing_link_id AND provider='stripe'
  FOR UPDATE;

  IF NOT FOUND THEN
    UPDATE public.project_billing_events
    SET processing_error='Billing link not found or provider mismatch'
    WHERE id=v_event_id;
    RETURN false;
  END IF;

  IF v_link.provider_checkout_id IS DISTINCT FROM p_checkout_id
     OR v_link.amount_cents IS DISTINCT FROM p_amount_cents
     OR v_link.currency IS DISTINCT FROM lower(p_currency) THEN
    UPDATE public.project_billing_events
    SET processing_error='Checkout reference, amount, or currency mismatch'
    WHERE id=v_event_id;
    RETURN false;
  END IF;

  IF p_event_type IN ('checkout.session.completed','checkout.session.async_payment_succeeded')
     AND p_payment_status='paid' THEN
    UPDATE public.project_billing_links
    SET status='paid',
        paid_at=coalesce(paid_at,now()),
        provider_payment_intent_id=coalesce(p_payment_intent_id,provider_payment_intent_id)
    WHERE id=v_link.id;
  ELSIF p_event_type='checkout.session.expired' AND v_link.status <> 'paid' THEN
    UPDATE public.project_billing_links SET status='expired' WHERE id=v_link.id;
  ELSIF p_event_type='charge.refunded' THEN
    UPDATE public.project_billing_links SET status='void' WHERE id=v_link.id;
  END IF;

  UPDATE public.project_billing_events SET processed_at=now() WHERE id=v_event_id;
  RETURN true;
END;
$$;

ALTER FUNCTION public.delivery_create_stripe_billing_draft(uuid,text,bigint,text) OWNER TO postgres;
ALTER FUNCTION public.delivery_finalize_stripe_checkout(uuid,text,text) OWNER TO postgres;
ALTER FUNCTION public.delivery_fail_stripe_checkout(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_reconcile_stripe_event(text,text,uuid,text,text,bigint,text,text,jsonb) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.delivery_create_stripe_billing_draft(uuid,text,bigint,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_finalize_stripe_checkout(uuid,text,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.delivery_fail_stripe_checkout(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.delivery_reconcile_stripe_event(text,text,uuid,text,text,bigint,text,text,jsonb) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.delivery_create_stripe_billing_draft(uuid,text,bigint,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_finalize_stripe_checkout(uuid,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.delivery_fail_stripe_checkout(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.delivery_reconcile_stripe_event(text,text,uuid,text,text,bigint,text,text,jsonb) TO service_role;

COMMIT;
