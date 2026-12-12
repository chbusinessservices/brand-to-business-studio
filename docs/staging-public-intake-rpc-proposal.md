# Staging public-intake RPC migration proposal

**Status: design-only proposal. Do not execute this SQL or deploy caller changes.**

This proposal is based on the active TypeScript and Drizzle schema in
`fix/asset-6-migration-chain`. It does not change Netlify, Supabase, application
code, GitHub, or deployments. The request-IP trust model and signed server
assertion are not established; the SQL below is intentionally incomplete and
is a hard no-apply gate.

## Current behavior and exact payloads

`submitInquiry` accepts `name`, `email`, `businessName`, optional `website`,
`message`, `serviceInterest`, `company`, and `elapsedMs`. Its parser trims
name/email/business name/message, constrains lengths, validates the optional
website, and allows only `CODE`, `SHIELD`, `SIGNAL`, `SYSTEM`, and
`General Inquiry`. The handler rejects a filled honeypot or a form submitted in
under 3 seconds. It inserts `source = 'website'`.

`submitBackupAssessment` accepts `name`, `email`, `businessName`, optional
`website`, exactly ten `{ area, question, score }` answers, `score`, literal
`consent: true`, `company`, and `elapsedMs`. The score must equal the answer
sum. It inserts `source = 'business_backup_check'` and formats the answers into
the inquiry message.

Both currently count submissions from the last hour by IP hash and from the
last day by email, then insert and return an ID. The IP hash namespaces differ:
`ch-inquiry:` for the standard form and `ch-backup-check:` for the assessment;
email limits are shared. The current separate count/insert operations can race.
The proposal preserves the per-flow IP namespaces and makes the count/insert
atomic.

The table already has the required contact, business, message, service,
source/status, and IP-hash columns. Existing grants deny direct `anon` access;
authenticated dashboard operations remain owner-RLS-controlled.

## Security design

- Keep `private` out of Supabase's exposed Data API schemas. Verify that setting
  before and after deployment; do not add `private` to exposed schemas.
- Public entry points are `SECURITY INVOKER`; each pins the flow/source value.
  The RPC must also require a short-lived server-authenticated assertion; a
  publishable key and `anon` role alone do not prove that a call came through
  the application server.
- A private implementation function is `SECURITY DEFINER`, owned by a new
  `NOLOGIN`, `NOBYPASSRLS` role. It receives no `SELECT` privilege or policy on
  `public.inquiries`; it may insert only the application fields. Rate-limit
  reads use a separate private table containing only hashed keys, flow labels,
  nonces, and timestamps. Its UUID is generated inside the function and
  inserted explicitly, so the role does not need `SELECT` on `inquiries` for
  `INSERT ... RETURNING`.
- The invoker wrappers must have permission to call the private helper, so
  `anon` needs `USAGE` on the unexposed `private` schema and `EXECUTE` on that
  helper; `authenticated` receives neither. This is not a PostgREST API while
  `private` is excluded from exposed schemas. If policy requires no execute
  privilege on a private function for API roles, stop and re-review the
  wrapper security model; do not silently make the wrappers `SECURITY DEFINER`.
- The role must have no login, no superuser or RLS-bypass attribute, no
  membership grants in either direction, and must not own `public.inquiries`.
  Because it is not the table owner and has no `BYPASSRLS`, its definer
  function remains subject to the dedicated INSERT policy.
- Privileged function has `search_path = ''` and schema-qualified relations.
- The caller cannot supply `ip_hash`, `source`, `status`, ownership, workflow
  notes, or notification fields. `status` relies on the table's `new` default;
  those internal columns are not in the role's INSERT grant.
- The real request path is browser → TanStack server function on Netlify →
  Supabase PostgREST. `request.headers` at PostgREST describes the
  server-to-Supabase request unless the original client address is explicitly
  forwarded. A forwarded header is not trustworthy just because it is
  documented. Direct anonymous calls to the public RPC must not be able to
  choose an IP bucket or bypass the Netlify ingress limiter.
- If the actual Netlify request context provides a trusted client address, the
  server must compute the existing flow-prefixed hash
  (`sha256("ch-inquiry:" + trustedIp)` or
  `sha256("ch-backup-check:" + trustedIp)`) and produce a short-lived HMAC
  assertion bound to that hash, the normalized email hash, fixed flow,
  timestamp, and one-time nonce. The database must verify it before inserting
  or counting a network bucket. The assertion must be signed over a canonical
  representation, expire quickly, and bind the normalized email and fixed
  flow so neither can be swapped. Replays must be rejected even under
  concurrency. The HMAC secret must be staging-only, server-side, and
  separately managed in Netlify and Supabase; it must not be a `VITE_` value
  or affect Production. The database verification path must not expose the
  secret or grant the intake role broad access to secret storage. If this
  signal, verification boundary, or secret cannot be safely established, stop:
  use a verified anti-abuse gateway that covers both the app route and direct
  RPC, or do not adopt this public-RPC design. Email-only limits are not an
  equivalent anti-abuse control.
- The verifier must have an explicit least-privilege owner and secret-read
  mechanism, no access to `public.inquiries`, and no `BYPASSRLS` attribute.
  Revoke its default `EXECUTE` from `PUBLIC`, `anon`, `authenticated`, and
  `service_role`; grant execution only to `intake_writer`. Do not implement
  or grant the verifier until its ownership and secret-storage path are
  independently reviewed.
- Do not derive a trusted IP from a client-supplied hash or raw
  `X-Forwarded-For`; do not store raw IPs. The current unkeyed SHA-256 hash is
  pseudonymous, not irrecoverable.

## Conditional SQL design

**Preflight before any application:** confirm there is no existing `private`
schema or `intake_writer` role with unrelated objects/grants; confirm
`private` is not Data API-exposed; confirm `pgcrypto` is installed in schema
`extensions`; verify the Netlify ingress address source and header sanitization;
and approve a server-only HMAC secret and rotation path. If any check fails,
stop and revise this proposal rather than applying it.

The SQL is a review scaffold, **not an executable migration**. In particular,
`private.verify_intake_assertion(jsonb, text, text) RETURNS jsonb` is a
required but intentionally undefined boundary until the trusted Netlify
request context and HMAC storage/verification design are reviewed. It must
return only the signed flow-prefixed `network_hash` and one-time `nonce_hash`,
and reject missing, expired, replayed, forged, mismatched-flow, or
mismatched-email assertions. Do not fill it in by reading `request.headers` in
Postgres or trusting a caller-supplied hash.

```sql
BEGIN;

CREATE ROLE intake_writer NOLOGIN NOINHERIT NOBYPASSRLS;
CREATE SCHEMA private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

GRANT USAGE ON SCHEMA public, extensions TO intake_writer;
GRANT USAGE ON SCHEMA private TO intake_writer;
GRANT INSERT (
  id, name, email, business_name, website, message, service_interest,
  source, ip_hash, notification_status
) ON public.inquiries TO intake_writer;
GRANT EXECUTE ON FUNCTION extensions.digest(bytea, text) TO intake_writer;

CREATE POLICY inquiries_intake_writer_insert
  ON public.inquiries FOR INSERT TO intake_writer
  WITH CHECK (
    ip_hash IS NOT NULL
    AND notification_status = 'not_configured'
    AND source = ANY (ARRAY['website', 'business_backup_check']::text[])
  );

CREATE TABLE private.intake_rate_limit_events (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  flow text NOT NULL CHECK (flow = ANY (ARRAY['website', 'business_backup_check']::text[])),
  email_hash text NOT NULL,
  network_hash text NOT NULL,
  nonce_hash text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
CREATE INDEX intake_rate_email_created_idx
  ON private.intake_rate_limit_events (email_hash, created_at DESC);
CREATE INDEX intake_rate_network_flow_created_idx
  ON private.intake_rate_limit_events (network_hash, flow, created_at DESC);

ALTER TABLE private.intake_rate_limit_events ENABLE ROW LEVEL SECURITY;
GRANT SELECT (email_hash, network_hash, flow, nonce_hash, created_at),
      INSERT (email_hash, network_hash, flow, nonce_hash),
      DELETE ON private.intake_rate_limit_events TO intake_writer;
CREATE POLICY intake_rate_limit_read
  ON private.intake_rate_limit_events FOR SELECT TO intake_writer
  USING (true);
CREATE POLICY intake_rate_limit_insert
  ON private.intake_rate_limit_events FOR INSERT TO intake_writer
  WITH CHECK (
    flow = ANY (ARRAY['website', 'business_backup_check']::text[])
    AND pg_catalog.char_length(email_hash) = 64
    AND pg_catalog.char_length(network_hash) = 64
    AND pg_catalog.char_length(nonce_hash) = 64
  );
CREATE POLICY intake_rate_limit_prune
  ON private.intake_rate_limit_events FOR DELETE TO intake_writer
  USING (created_at < pg_catalog.now() - INTERVAL '24 hours');

GRANT CREATE ON SCHEMA private TO intake_writer;

CREATE FUNCTION private.submit_intake(p_payload jsonb, p_flow text, p_assertion jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_allowed text[];
  v_ip_hash text;
  v_nonce_hash text;
  v_email_hash text;
  v_name text;
  v_email text;
  v_business_name text;
  v_website text;
  v_message text;
  v_company text;
  v_elapsed integer;
  v_service_interest text[];
  v_answers jsonb;
  v_answer jsonb;
  v_assertion jsonb;
  v_area text;
  v_question text;
  v_answer_score integer;
  v_total_score integer := 0;
  v_score integer;
  v_ip_count bigint;
  v_email_count bigint;
  v_inserted_count integer;
  v_ip_lock bigint;
  v_email_lock bigint;
  v_id uuid;
BEGIN
  IF p_flow IS NULL
     OR p_flow NOT IN ('website', 'business_backup_check')
     OR p_payload IS NULL
     OR pg_catalog.jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR pg_catalog.pg_column_size(p_payload) > 8192
     OR p_assertion IS NULL
     OR pg_catalog.jsonb_typeof(p_assertion) IS DISTINCT FROM 'object'
     OR pg_catalog.pg_column_size(p_assertion) > 2048 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid submission';
  END IF;

  v_allowed := CASE p_flow
    WHEN 'website' THEN ARRAY[
      'name', 'email', 'businessName', 'website', 'message',
      'serviceInterest', 'company', 'elapsedMs'
    ]::text[]
    ELSE ARRAY[
      'name', 'email', 'businessName', 'website', 'answers', 'score',
      'consent', 'company', 'elapsedMs'
    ]::text[]
  END;

  IF EXISTS (
    SELECT 1
    FROM pg_catalog.jsonb_object_keys(p_payload) AS k(key)
    WHERE NOT (k.key = ANY (v_allowed))
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Unknown submission field';
  END IF;

  IF pg_catalog.jsonb_typeof(p_payload -> 'name') IS DISTINCT FROM 'string'
     OR pg_catalog.jsonb_typeof(p_payload -> 'email') IS DISTINCT FROM 'string'
     OR pg_catalog.jsonb_typeof(p_payload -> 'businessName') IS DISTINCT FROM 'string'
     OR pg_catalog.jsonb_typeof(p_payload -> 'company') IS DISTINCT FROM 'string'
     OR pg_catalog.jsonb_typeof(p_payload -> 'elapsedMs') IS DISTINCT FROM 'number'
     OR (p_payload ->> 'elapsedMs') !~ '^[0-9]{1,8}$' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid submission';
  END IF;

  v_name := pg_catalog.btrim(p_payload ->> 'name');
  v_email := pg_catalog.lower(pg_catalog.btrim(p_payload ->> 'email'));
  v_business_name := pg_catalog.btrim(p_payload ->> 'businessName');
  v_company := pg_catalog.btrim(p_payload ->> 'company');
  v_elapsed := (p_payload ->> 'elapsedMs')::integer;

  IF pg_catalog.char_length(v_name) NOT BETWEEN 2 AND 100
     OR pg_catalog.char_length(v_email) NOT BETWEEN 1 AND 255
     OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
     OR pg_catalog.char_length(v_business_name) NOT BETWEEN 1 AND 150
     OR v_elapsed NOT BETWEEN 0 AND 86400000 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid submission';
  END IF;

  IF p_payload ? 'website'
     AND pg_catalog.jsonb_typeof(p_payload -> 'website') IS DISTINCT FROM 'string' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid website';
  END IF;
  v_website := NULLIF(pg_catalog.btrim(p_payload ->> 'website'), '');
  IF v_website IS NOT NULL THEN
    IF pg_catalog.char_length(v_website) > 255
       OR (
         p_flow = 'website'
         AND (
           v_website ~ '[[:space:]]'
           OR v_website !~* '^(https?://)?[^/[:space:]]+\.[^/[:space:]]+([/?#].*)?$'
         )
       ) THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid website';
    END IF;
    IF v_website !~* '^https?://' THEN
      v_website := 'https://' || v_website;
    END IF;
  END IF;

  IF p_flow = 'website' THEN
    IF pg_catalog.jsonb_typeof(p_payload -> 'message') IS DISTINCT FROM 'string'
       OR pg_catalog.jsonb_typeof(p_payload -> 'serviceInterest') IS DISTINCT FROM 'array' THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid inquiry';
    END IF;
    v_message := pg_catalog.btrim(p_payload ->> 'message');
    IF pg_catalog.char_length(v_message) NOT BETWEEN 10 AND 2000
       OR pg_catalog.jsonb_array_length(p_payload -> 'serviceInterest') > 5
       OR EXISTS (
         SELECT 1
         FROM pg_catalog.jsonb_array_elements(p_payload -> 'serviceInterest') AS s(value)
         WHERE pg_catalog.jsonb_typeof(s.value) IS DISTINCT FROM 'string'
            OR (s.value #>> '{}') <> ALL (
              ARRAY['CODE', 'SHIELD', 'SIGNAL', 'SYSTEM', 'General Inquiry']::text[]
            )
       ) THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid inquiry';
    END IF;
    v_service_interest := ARRAY(
      SELECT s.value
      FROM pg_catalog.jsonb_array_elements_text(p_payload -> 'serviceInterest') AS s(value)
    );
    IF v_company <> '' OR v_elapsed < 3000 THEN
      RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'rejected');
    END IF;
  ELSE
    IF pg_catalog.jsonb_typeof(p_payload -> 'answers') IS DISTINCT FROM 'array'
       OR pg_catalog.jsonb_array_length(p_payload -> 'answers') <> 10
       OR pg_catalog.jsonb_typeof(p_payload -> 'score') IS DISTINCT FROM 'number'
       OR (p_payload ->> 'score') !~ '^[0-9]{1,2}$'
       OR pg_catalog.jsonb_typeof(p_payload -> 'consent') IS DISTINCT FROM 'boolean'
       OR p_payload ->> 'consent' <> 'true' THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid assessment';
    END IF;
    v_score := (p_payload ->> 'score')::integer;
    IF v_score NOT BETWEEN 10 AND 50 THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid assessment';
    END IF;
    v_answers := p_payload -> 'answers';
    v_message := 'BUSINESS BACKUP CHECK — SELF-REPORTED ASSESSMENT'
      || E'\nTotal score: ' || v_score::text || '/50'
      || E'\nInterpretation: a reflection prompt, not an audit or validated benchmark.'
      || E'\n';
    FOR v_answer IN
      SELECT a.value FROM pg_catalog.jsonb_array_elements(v_answers) AS a(value)
    LOOP
      IF pg_catalog.jsonb_typeof(v_answer) IS DISTINCT FROM 'object'
         OR EXISTS (
           SELECT 1
           FROM pg_catalog.jsonb_object_keys(v_answer) AS k(key)
           WHERE NOT (k.key = ANY (ARRAY['area', 'question', 'score']::text[]))
         )
         OR pg_catalog.jsonb_typeof(v_answer -> 'area') IS DISTINCT FROM 'string'
         OR pg_catalog.jsonb_typeof(v_answer -> 'question') IS DISTINCT FROM 'string'
         OR pg_catalog.jsonb_typeof(v_answer -> 'score') IS DISTINCT FROM 'number'
         OR (v_answer ->> 'score') !~ '^[1-5]$' THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid assessment answer';
      END IF;
      v_area := v_answer ->> 'area';
      v_question := v_answer ->> 'question';
      v_answer_score := (v_answer ->> 'score')::integer;
      IF pg_catalog.char_length(v_area) NOT BETWEEN 1 AND 100
         OR pg_catalog.char_length(v_question) NOT BETWEEN 1 AND 300 THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid assessment answer';
      END IF;
      v_total_score := v_total_score + v_answer_score;
      v_message := v_message || E'\n' || v_area || ' — '
        || v_answer_score::text || '/5' || E'\n' || v_question;
    END LOOP;
    IF v_total_score <> v_score THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Assessment score mismatch';
    END IF;
    v_message := v_message
      || E'\n\nPrivacy consent: accepted for CH to receive and respond to this assessment request.';
    v_service_interest := ARRAY['Business Backup Check']::text[];
    IF v_company <> '' OR v_elapsed < 3000 THEN
      RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'rejected');
    END IF;
  END IF;

  v_email_hash := pg_catalog.encode(
    extensions.digest(pg_catalog.convert_to('ch-email:' || v_email, 'UTF8'), 'sha256'),
    'hex'
  );
  -- Implement and review this verifier only after the Netlify request source
  -- and server-only assertion secret are confirmed. It must reject missing,
  -- expired, replayed, mismatched-flow, and mismatched-email assertions.
  v_assertion := private.verify_intake_assertion(p_assertion, p_flow, v_email_hash);
  v_ip_hash := v_assertion ->> 'network_hash';
  v_nonce_hash := v_assertion ->> 'nonce_hash';
  IF v_ip_hash IS NULL
     OR v_nonce_hash IS NULL
     OR v_ip_hash !~ '^[0-9a-f]{64}$'
     OR v_nonce_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid server assertion';
  END IF;
  v_ip_lock := pg_catalog.hashtextextended('ip:' || p_flow || ':' || v_ip_hash, 0);
  v_email_lock := pg_catalog.hashtextextended('email:' || v_email_hash, 0);
  IF v_ip_lock < v_email_lock THEN
    PERFORM pg_catalog.pg_advisory_xact_lock(v_ip_lock);
    PERFORM pg_catalog.pg_advisory_xact_lock(v_email_lock);
  ELSIF v_ip_lock > v_email_lock THEN
    PERFORM pg_catalog.pg_advisory_xact_lock(v_email_lock);
    PERFORM pg_catalog.pg_advisory_xact_lock(v_ip_lock);
  ELSE
    PERFORM pg_catalog.pg_advisory_xact_lock(v_ip_lock);
  END IF;

  DELETE FROM private.intake_rate_limit_events AS i
   WHERE i.created_at < pg_catalog.clock_timestamp() - INTERVAL '24 hours';

  SELECT pg_catalog.count(i.email_hash)
    INTO v_ip_count
    FROM private.intake_rate_limit_events AS i
   WHERE i.network_hash = v_ip_hash
     AND i.flow = p_flow
     AND i.created_at >= pg_catalog.clock_timestamp() - INTERVAL '1 hour';
  SELECT pg_catalog.count(i.email_hash)
    INTO v_email_count
    FROM private.intake_rate_limit_events AS i
   WHERE i.email_hash = v_email_hash
     AND i.created_at >= pg_catalog.clock_timestamp() - INTERVAL '24 hours';

  IF v_ip_count >= 3 OR v_email_count >= 3 THEN
    RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'rate_limited');
  END IF;

  v_id := pg_catalog.gen_random_uuid();
  INSERT INTO private.intake_rate_limit_events (
    flow, email_hash, network_hash, nonce_hash
  )
  VALUES (p_flow, v_email_hash, v_ip_hash, v_nonce_hash)
  ON CONFLICT (nonce_hash) DO NOTHING;
  GET DIAGNOSTICS v_inserted_count = ROW_COUNT;
  IF v_inserted_count = 0 THEN
    RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'rejected');
  END IF;

  INSERT INTO public.inquiries (
    id, name, email, business_name, website, message, service_interest,
    source, ip_hash, notification_status
  )
  VALUES (
    v_id, v_name, v_email, v_business_name, v_website, v_message, v_service_interest,
    p_flow, v_ip_hash, 'not_configured'
  );

  RETURN pg_catalog.jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

ALTER FUNCTION private.submit_intake(jsonb, text, jsonb) OWNER TO intake_writer;
REVOKE CREATE ON SCHEMA private FROM intake_writer;

CREATE FUNCTION public.submit_public_inquiry(p_payload jsonb, p_assertion jsonb)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.submit_intake(p_payload, 'website', p_assertion);
$function$;

CREATE FUNCTION public.submit_backup_assessment(p_payload jsonb, p_assertion jsonb)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.submit_intake(p_payload, 'business_backup_check', p_assertion);
$function$;

REVOKE ALL ON FUNCTION public.submit_public_inquiry(jsonb, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.submit_backup_assessment(jsonb, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.submit_intake(jsonb, text, jsonb) FROM PUBLIC, anon, authenticated, service_role;

GRANT USAGE ON SCHEMA private TO anon;
GRANT EXECUTE ON FUNCTION private.submit_intake(jsonb, text, jsonb) TO anon;
GRANT EXECUTE ON FUNCTION public.submit_public_inquiry(jsonb, jsonb) TO anon;
GRANT EXECUTE ON FUNCTION public.submit_backup_assessment(jsonb, jsonb) TO anon;

COMMIT;
```

### Draft review blockers

1. **IP header trust is not yet demonstrated.** The function rejects a missing
   or invalid signed assertion, but it does not establish that Netlify's
   address source is trustworthy. The active handlers currently prefer
   `cf-connecting-ip`, then `x-real-ip`, then the first `x-forwarded-for`
   value, with `unknown` as a fallback; none is verified here. Test the actual
   staging ingress by sending requests from one client with different forged
   `X-Forwarded-For` values and unique test emails. The trusted Netlify address
   and signed hash must remain stable and the fourth request must be limited.
   If trust cannot be established, do not use this SQL.
2. Verify the empty `private` schema is not exposed in Data API settings. With
   the invoker wrappers, `anon` needs execution on the private helper for the
   wrappers to call it, but `authenticated` must not receive that privilege.
   Exposure must therefore be controlled by the schema allowlist as well as
   Postgres grants.
3. Confirm `extensions.digest(bytea, text)` exists and the deploy role can
   create/alter the `intake_writer` role and function ownership. The SQL
   assumes `private` and `intake_writer` do not already exist.
4. The `website` SQL validation is a conservative regular-expression check,
   not a byte-for-byte implementation of JavaScript `URL`. Run edge-case
   parity tests against the active Zod schema before accepting it.
5. Existing IP hashes use the flow-specific prefixes shown above but derive
   their input from the current header selection, whose trust is unverified.
   Confirm the trusted Netlify address normalization and preserve the current
   hash format where possible. If old and new hashes differ, account for the
   one-hour transition window; the existing 24-hour email limit remains based
   on normalized email.

## Application integration plan

Only after the request assertion design is verified, complete
`private.verify_intake_assertion`, and pass all database tests, change the two
active server functions to call their respective RPC with the parsed payload
and a server-generated assertion using the publishable-key Supabase client.
The assertion must be created from a verified Netlify request-context address,
never a browser-provided IP/header/hash, and must not be sent to browser code.
Map `{ ok: true, id }`,
`{ ok: false, code: 'rate_limited' }`, and `{ ok: false, code: 'rejected' }`
to the existing result types; surface unexpected RPC errors as
`server_error`. Do not send an IP or IP hash in JSON. Remove the dynamic
`supabaseAdmin` imports from these two handlers only after the new path is
validated. Do not modify the generated `client.server.ts`.

The Netlify server-only assertion secret and its Supabase verification
material are additional prerequisites. They are not substitutes for the
service-role key in the browser, and they must not be `VITE_` variables. If
branch-only secret handling is unavailable, do not broaden them to Production
or all deploy contexts; stop this migration.

The current example names the secret `AUTH_SERVICE_ROLE`, while runtime code
uses `SUPABASE_SERVICE_ROLE_KEY`. This proposal avoids requiring that key for
these two endpoints, but other code or operations must be checked before
removing any existing staging variable.

## Acceptance tests (run only after separate approval)

Use an isolated staging copy or clearly tagged synthetic records and clean up
afterward. The following negative checks use the existing
`@supabase/supabase-js` dependency and require only the staging URL and
publishable key. Direct RPC calls without a valid server assertion must fail:

```js
import assert from "node:assert/strict";
import { createClient } from "@supabase/supabase-js";

const supabase = createClient(
  process.env.STAGING_SUPABASE_URL,
  process.env.STAGING_SUPABASE_PUBLISHABLE_KEY,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

const validInquiry = {
  name: "Migration Test",
  email: `migration-test-${Date.now()}@example.invalid`,
  businessName: "Migration Test Studio",
  website: "example.com",
  message: "Testing the staging inquiry RPC.",
  serviceInterest: ["SYSTEM"],
  company: "",
  elapsedMs: 5000,
};

const directRpc = await supabase.rpc("submit_public_inquiry", {
  p_payload: validInquiry,
  p_assertion: {},
});
assert.ok(directRpc.error);

const invalidInquiry = await supabase.rpc("submit_public_inquiry", {
  p_payload: { ...validInquiry, status: "completed" },
  p_assertion: {},
});
assert.ok(invalidInquiry.error);

const honeypot = await supabase.rpc("submit_public_inquiry", {
  p_payload: { ...validInquiry, email: `honeypot-${Date.now()}@example.invalid`, company: "filled" },
  p_assertion: {},
});
assert.equal(honeypot.error, null);
assert.deepEqual(honeypot.data, { ok: false, code: "rejected" });

const answers = Array.from({ length: 10 }, (_, i) => ({
  area: `Area ${i + 1}`,
  question: `Question ${i + 1}`,
  score: 3,
}));
const assessment = await supabase.rpc("submit_backup_assessment", {
  p_payload: {
    name: "Migration Test",
    email: `assessment-test-${Date.now()}@example.invalid`,
    businessName: "Migration Test Studio",
    answers,
    score: 30,
    consent: true,
    company: "",
    elapsedMs: 5000,
  },
  p_assertion: {},
});
assert.ok(assessment.error);

const invalidAssessment = await supabase.rpc("submit_backup_assessment", {
  p_payload: {
    name: "Migration Test",
    email: `invalid-assessment-${Date.now()}@example.invalid`,
    businessName: "Migration Test Studio",
    answers,
    score: 29,
    consent: true,
    company: "",
    elapsedMs: 5000,
  },
  p_assertion: {},
});
assert.ok(invalidAssessment.error);

const directSelect = await supabase.from("inquiries").select("id").limit(1);
assert.ok(directSelect.error);

const directInsert = await supabase.from("inquiries").insert({
  name: "Must be denied",
  email: `direct-insert-${Date.now()}@example.invalid`,
  business_name: "Must be denied",
  message: "Direct anonymous inserts must remain denied.",
});
assert.ok(directInsert.error);

const forbiddenField = await supabase.rpc("submit_public_inquiry", {
  p_payload: { ...validInquiry, email: `forbidden-${Date.now()}@example.invalid`, status: "new" },
  p_assertion: {},
});
assert.ok(forbiddenField.error);
```

Additional required checks:

- Valid inquiry and assessment submissions must be exercised through the
  actual Netlify-hosted server-function path with a valid, short-lived
  assertion. A valid payload must create one row with the expected `source`;
  malformed payloads must not insert. The database function is not yet
  implemented for this signed path, so these checks are a gate, not a result.
- Assessment payloads with malformed answers, wrong score, false consent,
  oversized values, or unknown keys do not insert.
- Forbidden fields: attempts to set `status`, `assigned_owner`, `internal_notes`,
  `next_action`, `notification_status`, or `ip_hash` through the server-function
  path are rejected or ignored by its validator; verify no inserted row
  contains caller-controlled values. The DB role cannot insert `status` or
  workflow fields, and the table defaults must be verified to produce
  `status = 'new'`, null ownership/notes, and `notification_status =
  'not_configured'`.
- Email rate limit: four submissions for one normalized email over 24 hours
  yield three successes at most and then `rate_limited`.
- IP spoof test: exercise the full browser → Netlify → Supabase path from one
  real client while varying forged `X-Forwarded-For` values. Verify that
  Netlify's trusted request-context address and signed network hash do not
  change, and the fourth request is rate-limited. Also call each public RPC
  directly with no assertion, a forged assertion, an expired assertion, a
  mismatched email/flow assertion, and a replayed nonce; all must be denied.
  Do not run until the assertion design and test-data cleanup path are agreed.
- Concurrency: issue at least eight same-IP requests concurrently with unique
  emails against an empty/isolated test dataset; no more than three may insert.
  Repeat with the same normalized email and distinct verified network hashes.
  Confirm each accepted request and its counter event commit atomically.
- Inspect SQL grants: `anon` has no table `SELECT` or `INSERT`; the
  `intake_writer` has no `SELECT`, `UPDATE`, or `DELETE` on `public.inquiries`
  and only the selected-column `INSERT` grants; its only read surface is the
  private hashed-counter table. The two public functions are executable by
  `anon` but not `authenticated`; `private` is absent from the exposed-schema
  list. Verify a direct REST call to the private helper cannot be routed.
- Sign in as the allowlisted owner and verify dashboard read/update still
  succeeds under existing RLS; verify a non-admin authenticated user cannot
  read or update inquiry rows.

The SQL and end-to-end tests above have **not** been run. In particular, the
staging request path, Netlify client-IP trust, assertion verification, RLS
policy behavior, and function grants remain unverified.

Before implementation approval, run this direct PostgreSQL privilege/RLS test
as a database owner in a disposable staging transaction. The INSERT must
succeed while `intake_writer` is the active role; after resetting the role,
the owner query must return `true`; then roll back the transaction. An INSERT
failure or any unexpected default is a hard stop, not a reason to broaden the
role grants.

```sql
BEGIN;
SET LOCAL ROLE intake_writer;
INSERT INTO public.inquiries (
  id, name, email, business_name, message, service_interest,
  source, ip_hash, notification_status
)
VALUES (
  '00000000-0000-4000-8000-000000000001',
  'RPC privilege test',
  'rpc-privilege-test@example.invalid',
  'RPC privilege test',
  'Synthetic insert for staging RLS validation.',
  ARRAY['SYSTEM']::text[],
  'website',
  pg_catalog.repeat('a', 64),
  'not_configured'
);
RESET ROLE;
SELECT status = 'new'
   AND assigned_owner IS NULL
   AND next_action IS NULL
   AND internal_notes IS NULL
   AND notification_status = 'not_configured' AS safe_defaults_applied
  FROM public.inquiries
 WHERE id = '00000000-0000-4000-8000-000000000001';
ROLLBACK;
```

Run the following SQL grant assertions as a database owner after applying the
completed proposal; every result must be `true`. These checks do not replace
the required end-to-end RLS policy test:

```sql
SELECT
  EXISTS (
    SELECT 1
      FROM pg_catalog.pg_roles AS r
     WHERE r.rolname = 'intake_writer'
       AND NOT r.rolcanlogin
       AND NOT r.rolsuper
       AND NOT r.rolbypassrls
  ) AS intake_role_is_nonlogin_nonbypass,
  NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_auth_members AS m
      WHERE m.roleid = pg_catalog.to_regrole('intake_writer')::oid
         OR m.member = pg_catalog.to_regrole('intake_writer')::oid
  ) AS intake_role_has_no_memberships,
  (
    SELECT c.relowner <> pg_catalog.to_regrole('intake_writer')::oid
      FROM pg_catalog.pg_class AS c
     WHERE c.oid = 'public.inquiries'::regclass
  ) AS intake_role_does_not_own_inquiries,
  NOT has_table_privilege('anon', 'public.inquiries', 'SELECT')
    AS anon_cannot_select_inquiries,
  NOT has_table_privilege('anon', 'public.inquiries', 'INSERT')
    AS anon_cannot_insert_inquiries,
  NOT has_any_column_privilege('anon', 'public.inquiries', 'SELECT')
    AS anon_has_no_column_select,
  NOT has_any_column_privilege('anon', 'public.inquiries', 'INSERT')
    AS anon_has_no_column_insert,
  NOT has_table_privilege('intake_writer', 'public.inquiries', 'SELECT')
    AS intake_cannot_select_inquiries,
  NOT has_any_column_privilege('intake_writer', 'public.inquiries', 'SELECT')
    AS intake_has_no_inquiry_column_select,
  NOT has_table_privilege('intake_writer', 'public.inquiries', 'UPDATE')
    AS intake_cannot_update_inquiries,
  NOT has_any_column_privilege('intake_writer', 'public.inquiries', 'UPDATE')
    AS intake_has_no_inquiry_column_update,
  NOT has_table_privilege('intake_writer', 'public.inquiries', 'DELETE')
    AS intake_cannot_delete_inquiries,
  has_column_privilege('intake_writer', 'public.inquiries', 'source', 'INSERT')
    AS intake_can_insert_source,
  has_column_privilege('intake_writer', 'public.inquiries', 'id', 'INSERT')
    AS intake_can_insert_generated_id,
  NOT has_column_privilege('intake_writer', 'public.inquiries', 'status', 'INSERT')
    AS intake_cannot_insert_status,
  NOT has_column_privilege('intake_writer', 'public.inquiries', 'internal_notes', 'INSERT')
    AS intake_cannot_insert_notes,
  NOT has_column_privilege('intake_writer', 'public.inquiries', 'assigned_owner', 'INSERT')
    AS intake_cannot_insert_owner,
  NOT has_column_privilege('intake_writer', 'public.inquiries', 'next_action', 'INSERT')
    AS intake_cannot_insert_next_action,
  NOT has_column_privilege('intake_writer', 'public.inquiries', 'notification_error', 'INSERT')
    AS intake_cannot_insert_notification_error,
  has_column_privilege(
    'intake_writer', 'private.intake_rate_limit_events', 'email_hash', 'SELECT'
  ) AS intake_can_read_counter_hashes,
  NOT has_table_privilege('anon', 'private.intake_rate_limit_events', 'SELECT')
    AS anon_cannot_read_counters,
  NOT has_any_column_privilege(
    'anon', 'private.intake_rate_limit_events', 'SELECT'
  ) AS anon_has_no_counter_column_select,
  has_function_privilege(
    'anon', 'public.submit_public_inquiry(jsonb,jsonb)', 'EXECUTE'
  )
    AS anon_can_call_inquiry_rpc,
  has_function_privilege(
    'anon', 'public.submit_backup_assessment(jsonb,jsonb)', 'EXECUTE'
  )
    AS anon_can_call_assessment_rpc,
  NOT has_function_privilege(
    'authenticated', 'public.submit_public_inquiry(jsonb,jsonb)', 'EXECUTE'
  ) AND NOT has_function_privilege(
    'authenticated', 'public.submit_backup_assessment(jsonb,jsonb)', 'EXECUTE'
  ) AS authenticated_cannot_call_public_rpcs,
  has_function_privilege(
    'anon', 'private.submit_intake(jsonb,text,jsonb)', 'EXECUTE'
  ) AS anon_can_reach_private_helper,
  NOT has_function_privilege(
    'authenticated', 'private.submit_intake(jsonb,text,jsonb)', 'EXECUTE'
  ) AS authenticated_cannot_reach_private_helper,
  has_function_privilege(
    'intake_writer', 'private.verify_intake_assertion(jsonb,text,text)', 'EXECUTE'
  ) AS intake_can_call_assertion_verifier;
```

## Rollout and rollback

1. Review the draft, resolve all five blockers, and approve a disposable test
   environment and cleanup path.
2. Apply the schema change only through the project’s approved database
   workflow; do not edit `drizzle/` or `supabase/migrations/` directly.
3. Run acceptance tests and inspect grants/RLS before changing application
   callers.
4. Update the two server functions in a separate approved code change; verify
   local tests/build and staging behavior before considering deployment.
5. Do not deploy until the rollback choice is explicit. Reverting the current
   server functions restores their `supabaseAdmin` dependency; if no
   branch-scoped service key is available, rollback to the old caller would
   break intake. Keep the new database functions in place and roll forward,
   or arrange a safe branch-only fallback before deployment.
6. After the application is rolled back or otherwise no longer calls the RPCs,
   the schema rollback is:

```sql
BEGIN;
REVOKE EXECUTE ON FUNCTION public.submit_public_inquiry(jsonb, jsonb) FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.submit_backup_assessment(jsonb, jsonb) FROM anon, authenticated;
DROP FUNCTION public.submit_public_inquiry(jsonb, jsonb);
DROP FUNCTION public.submit_backup_assessment(jsonb, jsonb);
REVOKE EXECUTE ON FUNCTION private.verify_intake_assertion(jsonb, text, text)
  FROM PUBLIC, anon, authenticated, intake_writer;
DROP FUNCTION private.verify_intake_assertion(jsonb, text, text);
REVOKE EXECUTE ON FUNCTION private.submit_intake(jsonb, text, jsonb) FROM anon, authenticated;
DROP FUNCTION private.submit_intake(jsonb, text, jsonb);
DROP POLICY inquiries_intake_writer_insert ON public.inquiries;
DROP POLICY intake_rate_limit_read ON private.intake_rate_limit_events;
DROP POLICY intake_rate_limit_insert ON private.intake_rate_limit_events;
DROP POLICY intake_rate_limit_prune ON private.intake_rate_limit_events;
REVOKE SELECT (email_hash, network_hash, flow, nonce_hash, created_at),
  INSERT (email_hash, network_hash, flow, nonce_hash),
  DELETE ON private.intake_rate_limit_events FROM intake_writer;
DROP TABLE private.intake_rate_limit_events;
REVOKE INSERT (
  id, name, email, business_name, website, message, service_interest,
  source, ip_hash, notification_status
) ON public.inquiries FROM intake_writer;
REVOKE EXECUTE ON FUNCTION extensions.digest(bytea, text) FROM intake_writer;
REVOKE USAGE ON SCHEMA public, extensions, private FROM intake_writer;
REVOKE USAGE ON SCHEMA private FROM anon, authenticated;
DROP ROLE intake_writer;
DROP SCHEMA private;
COMMIT;
```

Only drop `private` if the preflight established that this proposal created it
and no unrelated objects now exist in it. Revoke the private schema grants
only if this proposal added them. Remove and rotate the staging-only HMAC
verification material using the reviewed secret-store procedure; never alter
Production secrets. No Production or existing dashboard policies are part of
this proposal.

## References

- Active contracts: `src/lib/inquiries.functions.ts`,
  `src/lib/backup-assessment.functions.ts`, and `src/lib/inquiry-schema.ts`.
- Current grants and policies: `drizzle/migrations/0000_migration.sql` and
  `drizzle/migrations/0001_harden_inquiry_and_role_grants.sql`.
- [Supabase Database Functions: securing functions](https://supabase.com/docs/guides/database/functions)
- [Supabase Securing your API: request information and exposed schemas](https://supabase.com/docs/guides/api/securing-your-api)
