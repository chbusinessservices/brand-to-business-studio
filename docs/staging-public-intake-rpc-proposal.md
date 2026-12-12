# Staging public-intake RPC migration proposal

**Status: proposal only. Do not execute this SQL or deploy the caller changes yet.**

This proposal is based on the active TypeScript and Drizzle schema in
`fix/asset-6-migration-chain`. It does not change Netlify, Supabase, application
code, GitHub, or deployments. The critical request-IP trust check is still
unverified against the staging Supabase API gateway; that is a hard no-apply
gate.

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
  The server-side RPC client must use the publishable key without forwarding a
  user-session bearer token, so PostgREST executes these public submissions as
  `anon`.
- A private implementation function is `SECURITY DEFINER`, owned by a new
  `NOLOGIN`, `NOBYPASSRLS` role with only selected-column read and selected-
  column insert grants. RLS policies for that role are internal and do not
  grant table access to `anon` or `authenticated`.
- The invoker wrappers must have permission to call the private helper, so
  `anon` needs `USAGE` on the unexposed `private` schema and `EXECUTE` on that
  helper. This is not a PostgREST API while `private` is
  excluded from exposed schemas. If policy requires no execute privilege on a
  private function for API roles, stop and re-review the wrapper security
  model; do not silently make the wrappers `SECURITY DEFINER`.
- Privileged function has `search_path = ''` and schema-qualified relations.
- The caller cannot supply `ip_hash`, `source`, `status`, ownership, workflow
  notes, or notification fields. The function derives the IP hash and fixes
  all server-owned values.
- A candidate IP source is Supabase/PostgREST's `request.headers` setting and
  the first `X-Forwarded-For` value, as documented by Supabase. It is not
  trusted until the gateway overwrite/forwarding behavior passes the spoof
  test in the acceptance section. If a client can control the value, do not
  apply this design; choose a trusted edge rate limiter or another verified
  anti-abuse mechanism first.
- The existing IP hash is unkeyed SHA-256. This draft preserves that behavior
  and uses `pgcrypto`'s `extensions.digest`; it does not claim that a plain
  hash makes an IP irrecoverable. Confirm the extension exists in `extensions`
  before applying. A keyed HMAC would require a separately managed secret and
  a planned rotation strategy.

## Conditional SQL draft

**Preflight before any application:** confirm there is no existing `private`
schema or `intake_writer` role with unrelated objects/grants; confirm
`private` is not Data API-exposed; confirm `pgcrypto` is installed in schema
`extensions`; and complete the gateway IP spoof test. If any check fails, stop
and revise this proposal rather than applying it.

Run as the database migration owner in one transaction. The function body
rejects unknown keys, validates the active TypeScript field contract, derives
the IP from the request header (never from JSON), serializes rate-limit checks
with transaction-scoped advisory locks, and returns only an ID or a rejection
code.

```sql
BEGIN;

CREATE ROLE intake_writer NOLOGIN NOINHERIT NOBYPASSRLS;
CREATE SCHEMA private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

GRANT USAGE ON SCHEMA public, extensions TO intake_writer;
GRANT USAGE ON SCHEMA private TO intake_writer;
GRANT USAGE ON TYPE public.inquiry_status TO intake_writer;
GRANT SELECT (id, ip_hash, email, created_at)
  ON public.inquiries TO intake_writer;
GRANT INSERT (
  name, email, business_name, website, message, service_interest,
  source, ip_hash, notification_status
) ON public.inquiries TO intake_writer;
GRANT EXECUTE ON FUNCTION extensions.digest(text, text) TO intake_writer;

CREATE POLICY inquiries_intake_writer_read
  ON public.inquiries FOR SELECT TO intake_writer
  USING (true);

CREATE POLICY inquiries_intake_writer_insert
  ON public.inquiries FOR INSERT TO intake_writer
  WITH CHECK (
    status = 'new'::public.inquiry_status
    AND assigned_owner IS NULL
    AND next_action IS NULL
    AND internal_notes IS NULL
    AND notification_status = 'not_configured'
    AND notification_error IS NULL
    AND ip_hash IS NOT NULL
    AND source = ANY (ARRAY['website', 'business_backup_check']::text[])
  );

GRANT CREATE ON SCHEMA private TO intake_writer;

CREATE FUNCTION private.submit_intake(p_payload jsonb, p_flow text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_allowed text[];
  v_key text;
  v_headers jsonb;
  v_xff text;
  v_ip pg_catalog.inet;
  v_ip_hash text;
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
  v_area text;
  v_question text;
  v_answer_score integer;
  v_total_score integer := 0;
  v_score integer;
  v_ip_count bigint;
  v_email_count bigint;
  v_ip_lock bigint;
  v_email_lock bigint;
  v_id uuid;
BEGIN
  IF p_flow IS NULL
     OR p_flow NOT IN ('website', 'business_backup_check')
     OR p_payload IS NULL
     OR pg_catalog.jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN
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

  v_headers := COALESCE(
    NULLIF(pg_catalog.current_setting('request.headers', true), '')::jsonb,
    '{}'::jsonb
  );
  v_xff := v_headers ->> 'x-forwarded-for';
  IF v_xff IS NULL OR pg_catalog.btrim(v_xff) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Trusted client IP unavailable';
  END IF;
  v_ip := pg_catalog.btrim(pg_catalog.split_part(v_xff, ',', 1))::pg_catalog.inet;
  v_ip_hash := pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(
        CASE p_flow
          WHEN 'website' THEN 'ch-inquiry:'
          ELSE 'ch-backup-check:'
        END || pg_catalog.host(v_ip),
        'UTF8'
      ),
      'sha256'
    ),
    'hex'
  );

  v_ip_lock := pg_catalog.hashtextextended('ip:' || p_flow || ':' || v_ip_hash, 0);
  v_email_lock := pg_catalog.hashtextextended('email:' || v_email, 0);
  IF v_ip_lock < v_email_lock THEN
    PERFORM pg_catalog.pg_advisory_xact_lock(v_ip_lock);
    PERFORM pg_catalog.pg_advisory_xact_lock(v_email_lock);
  ELSIF v_ip_lock > v_email_lock THEN
    PERFORM pg_catalog.pg_advisory_xact_lock(v_email_lock);
    PERFORM pg_catalog.pg_advisory_xact_lock(v_ip_lock);
  ELSE
    PERFORM pg_catalog.pg_advisory_xact_lock(v_ip_lock);
  END IF;

  SELECT pg_catalog.count(i.id)
    INTO v_ip_count
    FROM public.inquiries AS i
   WHERE i.ip_hash = v_ip_hash
     AND i.created_at >= pg_catalog.clock_timestamp() - INTERVAL '1 hour';
  SELECT pg_catalog.count(i.id)
    INTO v_email_count
    FROM public.inquiries AS i
   WHERE pg_catalog.lower(i.email) = v_email
     AND i.created_at >= pg_catalog.clock_timestamp() - INTERVAL '24 hours';

  IF v_ip_count >= 3 OR v_email_count >= 3 THEN
    RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'rate_limited');
  END IF;

  INSERT INTO public.inquiries (
    name, email, business_name, website, message, service_interest,
    source, ip_hash, status, notification_status
  )
  VALUES (
    v_name, v_email, v_business_name, v_website, v_message, v_service_interest,
    p_flow, v_ip_hash, 'new'::public.inquiry_status, 'not_configured'
  )
  RETURNING id INTO v_id;

  RETURN pg_catalog.jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

ALTER FUNCTION private.submit_intake(jsonb, text) OWNER TO intake_writer;
REVOKE CREATE ON SCHEMA private FROM intake_writer;

CREATE FUNCTION public.submit_public_inquiry(p_payload jsonb)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.submit_intake(p_payload, 'website');
$function$;

CREATE FUNCTION public.submit_backup_assessment(p_payload jsonb)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.submit_intake(p_payload, 'business_backup_check');
$function$;

REVOKE ALL ON FUNCTION public.submit_public_inquiry(jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.submit_backup_assessment(jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.submit_intake(jsonb, text) FROM PUBLIC, anon, authenticated, service_role;

GRANT USAGE ON SCHEMA private TO anon;
GRANT EXECUTE ON FUNCTION private.submit_intake(jsonb, text) TO anon;
GRANT EXECUTE ON FUNCTION public.submit_public_inquiry(jsonb) TO anon;
GRANT EXECUTE ON FUNCTION public.submit_backup_assessment(jsonb) TO anon;

COMMIT;
```

### Draft review blockers

1. **IP header trust is not yet demonstrated.** The function intentionally
   raises rather than accepting a missing header, but a client-controlled
   `X-Forwarded-For` would still defeat the limit. Test the actual staging API
   gateway by sending several requests from one client with different forged
   `X-Forwarded-For` values and unique test emails. The same real client must
   still hit the third-per-hour IP limit. If that fails, do not use this SQL.
2. Verify the empty `private` schema is not exposed in Data API settings. With
   the invoker wrappers, the internal function also needs execution grants for
   `anon` and `authenticated`; exposure must therefore be controlled by the
   schema allowlist as well as Postgres grants.
3. Confirm `extensions.digest(text, text)` exists and the deploy role can
   create/alter the `intake_writer` role and function ownership. The SQL
   assumes `private` and `intake_writer` do not already exist.
4. The `website` SQL validation is a conservative regular-expression check,
   not a byte-for-byte implementation of JavaScript `URL`. Run edge-case
   parity tests against the active Zod schema before accepting it.
5. Existing IP hashes were created from Netlify-side headers. The new hash is
   based on Supabase's verified gateway value and canonical `inet` text; the
   two formats may differ. Account for the one-hour IP-limit transition window.
   The existing 24-hour email limit remains based on stored emails.

## Application integration plan

Only after the SQL proposal passes review and tests, change the two active
server functions to call their respective RPC with the parsed payload using
the publishable-key Supabase client. Map `{ ok: true, id }`,
`{ ok: false, code: 'rate_limited' }`, and `{ ok: false, code: 'rejected' }`
to the existing result types; surface unexpected RPC errors as
`server_error`. Do not send an IP or IP hash in JSON. Remove the dynamic
`supabaseAdmin` imports from these two handlers only after the new path is
validated. Do not modify the generated `client.server.ts`.

The current example names the secret `AUTH_SERVICE_ROLE`, while runtime code
uses `SUPABASE_SERVICE_ROLE_KEY`. This proposal avoids requiring that key for
these two endpoints, but other code or operations must be checked before
removing any existing staging variable.

## Acceptance tests (run only after separate approval)

Use an isolated staging copy or clearly tagged synthetic records and clean up
afterward. The following calls use the existing `@supabase/supabase-js`
dependency and require only the staging URL and publishable key:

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

const inquiry = await supabase.rpc("submit_public_inquiry", {
  p_payload: validInquiry,
});
assert.equal(inquiry.error, null);
assert.equal(inquiry.data.ok, true);
assert.match(inquiry.data.id, /^[0-9a-f-]{36}$/i);

const invalidInquiry = await supabase.rpc("submit_public_inquiry", {
  p_payload: { ...validInquiry, status: "completed" },
});
assert.ok(invalidInquiry.error);

const honeypot = await supabase.rpc("submit_public_inquiry", {
  p_payload: { ...validInquiry, email: `honeypot-${Date.now()}@example.invalid`, company: "filled" },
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
});
assert.equal(assessment.error, null);
assert.equal(assessment.data.ok, true);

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
});
assert.ok(forbiddenField.error);
```

Additional required checks:

- Assessment RPC: valid ten-answer payload creates one `business_backup_check`
  inquiry with score-matched message; missing/malformed answers, wrong score,
  false consent, oversized values, and unknown keys do not insert.
- Forbidden fields: attempts to set `status`, `assigned_owner`, `internal_notes`,
  `next_action`, `notification_status`, or `ip_hash` are rejected; verify no
  inserted row contains caller-controlled values.
- Email rate limit: four submissions for one normalized email over 24 hours
  yield three successes at most and then `rate_limited`.
- IP spoof test: from the same real client, submit with four different forged
  `X-Forwarded-For` values and unique emails; the fourth request must still be
  rate-limited. Repeat for both flow prefixes. Do not run until the test data
  cleanup path is agreed.
- Concurrency: issue at least eight same-IP requests concurrently with unique
  emails against an empty/isolated test dataset; no more than three may insert.
- Inspect SQL grants: `anon` has no table `SELECT` or `INSERT`; the
  `intake_writer` has only the selected-column read/insert grants and no
  `UPDATE`/`DELETE`; the two public functions are executable by `anon` but not
  `authenticated`; `private` is absent from the exposed-schema list.
- Sign in as the allowlisted owner and verify dashboard read/update still
  succeeds under existing RLS; verify a non-admin authenticated user cannot
  read or update inquiry rows.

The SQL and end-to-end tests above have **not** been run. In particular, the
staging gateway IP behavior and function grants remain unverified.

Run the following SQL grant assertions as a database owner after applying the
proposal; every result must be `true`:

```sql
SELECT
  NOT has_table_privilege('anon', 'public.inquiries', 'SELECT')
    AS anon_cannot_select_inquiries,
  NOT has_table_privilege('anon', 'public.inquiries', 'INSERT')
    AS anon_cannot_insert_inquiries,
  has_function_privilege('anon', 'public.submit_public_inquiry(jsonb)', 'EXECUTE')
    AS anon_can_call_inquiry_rpc,
  has_function_privilege('anon', 'public.submit_backup_assessment(jsonb)', 'EXECUTE')
    AS anon_can_call_assessment_rpc,
  NOT has_function_privilege('authenticated', 'public.submit_public_inquiry(jsonb)', 'EXECUTE')
    AS authenticated_cannot_call_public_rpc,
  has_column_privilege('intake_writer', 'public.inquiries', 'email', 'SELECT')
    AS intake_can_read_email_for_limit,
  NOT has_column_privilege('intake_writer', 'public.inquiries', 'message', 'SELECT')
    AS intake_cannot_read_messages,
  has_column_privilege('intake_writer', 'public.inquiries', 'source', 'INSERT')
    AS intake_can_set_fixed_source,
  NOT has_column_privilege('intake_writer', 'public.inquiries', 'status', 'INSERT')
    AS intake_cannot_set_status,
  NOT has_table_privilege('intake_writer', 'public.inquiries', 'UPDATE')
    AS intake_cannot_update,
  NOT has_table_privilege('intake_writer', 'public.inquiries', 'DELETE')
    AS intake_cannot_delete;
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
REVOKE EXECUTE ON FUNCTION public.submit_public_inquiry(jsonb) FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.submit_backup_assessment(jsonb) FROM anon, authenticated;
DROP FUNCTION public.submit_public_inquiry(jsonb);
DROP FUNCTION public.submit_backup_assessment(jsonb);
REVOKE EXECUTE ON FUNCTION private.submit_intake(jsonb, text) FROM anon, authenticated;
DROP FUNCTION private.submit_intake(jsonb, text);
DROP POLICY inquiries_intake_writer_read ON public.inquiries;
DROP POLICY inquiries_intake_writer_insert ON public.inquiries;
REVOKE SELECT (id, ip_hash, email, created_at), INSERT (
  name, email, business_name, website, message, service_interest,
  source, ip_hash, notification_status
) ON public.inquiries FROM intake_writer;
REVOKE USAGE ON TYPE public.inquiry_status FROM intake_writer;
REVOKE EXECUTE ON FUNCTION extensions.digest(text, text) FROM intake_writer;
REVOKE USAGE ON SCHEMA public, extensions, private FROM intake_writer;
REVOKE USAGE ON SCHEMA private FROM anon, authenticated;
DROP ROLE intake_writer;
DROP SCHEMA private;
COMMIT;
```

Only drop `private` if the preflight established that this proposal created it
and no unrelated objects now exist in it. Revoke the private schema grants
only if this proposal added them. No Production or existing dashboard policies
are part of this proposal.

## References

- Active contracts: `src/lib/inquiries.functions.ts`,
  `src/lib/backup-assessment.functions.ts`, and `src/lib/inquiry-schema.ts`.
- Current grants and policies: `drizzle/migrations/0000_migration.sql` and
  `drizzle/migrations/0001_harden_inquiry_and_role_grants.sql`.
- [Supabase Database Functions: securing functions](https://supabase.com/docs/guides/database/functions)
- [Supabase Securing your API: request information and exposed schemas](https://supabase.com/docs/guides/api/securing-your-api)
