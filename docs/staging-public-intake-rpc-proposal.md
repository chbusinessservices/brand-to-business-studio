# Asset 6 — Public-intake security specification

- **Version:** 1.2 draft
- **Status:** Design only; revised after initial review; independent re-review pending
- **Date:** 2026-12-12
- **Implementation authorization:** None

## 1. Scope and hard boundaries

This document consolidates the security design for a possible shared, public
intake path for the standard inquiry and business-backup-assessment forms. It
specifies intended identity, rate-limit, transaction, assertion, privilege,
and acceptance-test requirements. It is not an implementation plan or an
executable migration.

**No implementation, Production change, secret creation or disclosure, SQL
execution, deployment, or external environment change is authorized by this
document.** Do not treat examples of protocol fields or acceptance criteria as
permission to create database objects or change application callers. Any
future implementation requires a separate approval, independent review, and
environment-specific change plan. All tests below are **not run**.

The design is limited to the public intake boundary. Existing owner dashboard
read/update behavior and its authorization policies must remain unchanged.
Production secrets, configuration, and data are outside scope.

### Evidence and limitations

The repository evidence reviewed for this draft establishes that:

- `src/lib/inquiries.functions.ts` and
  `src/lib/backup-assessment.functions.ts` currently derive IP inputs from
  request headers, preferring `cf-connecting-ip`, then `x-real-ip`, then the
  first `x-forwarded-for` value, with `unknown` as a fallback. Neither handler
  uses platform `req.ip` or `context.ip`.
- The existing IP hashes are flow-prefixed and differ between those handlers.
  The existing persisted source values are `website` and
  `business_backup_check`.
- The configured Netlify preset's installed classic adapter assigns
  `req.ip` from `x-nf-client-connection-ip`. This does **not** establish that
  deployed ingress sanitizes that header, that clients cannot spoof it, or
  that the handlers can access the adapter value in the deployed runtime.
- The current handlers perform rate-limit counts and inquiry inserts as
  separate operations. Concurrent requests can therefore exceed the intended
  limits.

Deployed ingress behavior, runtime request-context access, existing counter
history, exact normalization parity, database privileges, Vault ACLs, and
target-database cryptographic support have not been independently verified.
No live staging or Production behavior is asserted here.

## 2. Decision and identity model

### Shared limits and immutable mappings

There will be one shared network/IP limit across both intake flows and one
shared normalized-email limit across both flows. A request accepted through
either flow consumes the same network bucket for that verified client address;
switching forms must not create another bucket. Email buckets likewise do not
vary by flow.

The signed protocol uses these immutable protocol flow IDs and maps them to
the existing persisted values:

| Protocol flow ID | Persisted inquiry `source` |
|---|---|
| `inquiry` | `website` |
| `backup_assessment` | `business_backup_check` |

The protocol IDs are not database source values. Preserve the existing
`source` values in storage and dashboard behavior. The caller cannot choose or
override either the flow ID or source; the public entry point fixes both as a
pair, and the verifier checks that pair.

### Trusted network identity policy

The server may accept a client address only from a **verified Netlify
platform-provided request context or adapter IP field**. The precise field
available to the deployed handler must be confirmed before implementation.
Reject a missing, malformed, ambiguous, or unsupported address and fail closed;
do not use `unknown`, a client-provided hash, or any forwarded header as a
fallback. In particular, do not use `cf-connecting-ip`, `x-real-ip`, or
`x-forwarded-for` for the new protocol.

The deployed ingress must be shown to remove or overwrite client-supplied
values for the selected platform address source. This spoof-resistance proof
is a **hard gate**, not an established fact. The adapter's observed mapping
from `x-nf-client-connection-ip` alone is not proof of ingress sanitization.
If the platform identity cannot be verified end to end, stop this design; do
not substitute a different unverified header.

Once the source is verified, convert exactly one parsed IP address to a
binary representation before hashing: IPv4 is its four address bytes and
IPv6 is its sixteen address bytes. Normalize IPv4-mapped IPv6 addresses to
the corresponding four-byte IPv4 form. Reject address lists, ports, zone
identifiers, malformed strings, and ambiguous input. Derive the
flow-independent network hash as
`SHA-256(UTF8("CHBS-IP-RATE-v1") || 0x00 || family || packed-address)`,
where `family` is the single byte `0x04` or `0x06` after mapped-address
normalization. This prevents textual IPv6 variants from creating separate
buckets. Never persist or log the raw address. A plain hash of an IP address
is pseudonymous, not irreversible; retention and access to the hash remain
security-sensitive.

Email identity must be derived from the same normalized email value used by
the active intake validation and current limits. Freeze the exact
normalization and hash input only after reconciling the two handlers and their
active schemas. Do not silently introduce different case-folding, trimming,
Unicode, or validation behavior in the RPC. Once that parity is confirmed,
derive the shared email key as
`SHA-256(UTF8("CHBS-EMAIL-RATE-v1") || 0x00 || UTF8(normalizedEmail))`.

## 3. Rate-limit continuity and atomic transaction design

### Limits and windows

The design retains the existing policy windows: network/IP history over one
hour and normalized-email history over 24 hours. The inspected handlers
reject when the current count is already at least three, so the intended
maximum is three accepted submissions per respective window; the fourth is
rejected. The window is rolling and includes records at the lower time
boundary (`created_at >= check_time - window`). The database operation will
capture one `check_time` for rate counting. This draft does not claim that
existing records or counters have already been reconciled.

### Transition from legacy hashes

The old IP hashes use different flow prefixes and were based on the current
header selection, including its `unknown` fallback. They are not equivalent
to the new shared, flow-independent trusted-network hash. Do not claim that
old IP history is preserved merely because the same address is later
presented. A conversion is permissible only if the legacy input canonical
form and source are demonstrated to match the verified address, and each
legacy flow-prefixed hash can be deterministically mapped without guessing.
Treat hashes based on untrusted or ambiguous headers as unverified history.

Before switching callers, quiesce the old handlers, prevent new calls to
them, and drain in-flight requests. Then either:

1. perform a reviewed, one-time backfill/reconciliation of eligible history
   into the new hashed counter representation, proving 1-hour IP and
   24-hour email coverage and normalization parity; or
2. if trusted new network identity cannot be safely mapped to legacy IP
   hashes, keep public intake closed until a full 24 hours after old handlers
   have been quiesced and drained. This deliberately sacrifices availability
   rather than resetting an active limit window. Do not enable the new path
   early or describe this as preserving each historical IP bucket.

The longer drain also lets all 1-hour IP history expire. If normalized-email
history cannot be safely backfilled, the same full 24-hour closed interval is
required; do not silently reset the shared email limit. Any lesser fallback
requires independent approval of an equivalent continuity control. Do not
run old and new handlers concurrently during cutover.

### Atomicity, serialization, and stored data

Each accepted request is one database transaction: validate the fixed flow,
source and payload; verify the signed assertion; acquire transaction-scoped
serialization for both the shared network key and normalized-email key in a
deterministic order; check the applicable one-hour and 24-hour counts; consume
the one-time nonce; and insert the inquiry. A limit rejection, nonce replay,
validation failure, or inquiry-insert failure must not leave a consumed
counter event or partial inquiry. The counter consumption and inquiry insert
commit or roll back together.

The serialization key for network identity is independent of flow. Email
serialization is independent of flow as well. A request must hold both locks
through counting and insertion so concurrent requests using the same network
key or email key cannot all observe the same under-limit count. Lock-key
collisions may conservatively serialize unrelated requests, but must never
split one logical key into multiple lock keys.

The proposed lock primitive is a PostgreSQL **transaction-level advisory
lock** with one 64-bit key per logical subject. Derive each key from a fixed,
versioned domain label and the lowercase hexadecimal digest:

- network lock input: `CHBS-RATE-LOCK-v1:network:<network_sha256>`
- email lock input: `CHBS-RATE-LOCK-v1:email:<email_sha256>`

Hash each complete UTF-8 input with
`pg_catalog.hashtextextended(input, 0)` to obtain the 64-bit advisory-lock
key. Record the PostgreSQL major version used for validation and repeat the
lock/concurrency review for any database major-version change. Never truncate
a digest or use flow-specific labels for the network lock. Sort the two
resulting signed 64-bit lock IDs numerically and acquire them in that order;
acquire only once if they are equal. A hash collision may serialize unrelated
subjects but cannot split one identical logical input into different lock
IDs. The lock is transaction-scoped and remains held through the count,
nonce consumption, inquiry insert, and commit or rollback.

This count-after-lock design depends on a transaction isolation/snapshot
contract: count statements must observe commits made by a transaction whose
lock was just released. The intended contract is PostgreSQL `READ COMMITTED`
with a fresh statement snapshot after lock acquisition, or a separately
verified equivalent that retries serialization failures safely. A transaction
using a stale repeatable-read snapshot must not be allowed to pass a quota
check based on stale counts. Verify this behavior on the actual target
database before approval. A retry is permitted only for an explicit
transaction-abort result known to have rolled back, and must retry the whole
transaction with the same assertion at most once. Do not retry when commit
outcome is uncertain; return a generic failure and let the caller request a
new assertion. Nonce uniqueness must prevent a successful retry from
creating a second inquiry.

The private counter representation is limited to network, email, and nonce
hashes plus timestamps. Do not store raw IPs, email addresses, submitted
payloads, inquiry IDs, or flow/source labels in the counter table. Apply
retention/pruning without granting the intake path inquiry-record reads.
Runtime rate checks must not `SELECT` from `public.inquiries`; no runtime
inquiry read is part of this design. A unique nonce hash is a replay defense,
not a quota mechanism: distinct valid nonces can be submitted concurrently,
so shared-key serialization and count-before-consume/insert are independently
required.

## 4. Signed server assertion protocol

The assertion proves that a trusted server signer authorized a particular
validated payload, flow/source pair, environment, key version, network
identity, normalized-email identity, and short validity interval. A public
publishable key or anonymous database role alone is not proof of server
origin. The browser never receives an assertion or signing secret.

### Cryptographic and encoding contract

- Use HMAC-SHA-256 with exactly 32 cryptographically random key bytes.
- Store/provision the key as base64url without padding. Decode strictly and
  require exactly 32 bytes; reject padding, invalid alphabet, noncanonical
  encodings, and wrong-length keys.
- The MAC is the full 32-byte HMAC-SHA-256 result, represented on the wire as
  canonical base64url without padding. Verification uses a constant-time
  comparison primitive; see the blocker below.
- The assertion includes a 32-byte cryptographically random nonce, encoded
  as canonical base64url without padding on the wire.
- Use a fixed binary frame, not ad hoc JSON concatenation. The frame is the
  fixed ASCII domain separator `CH-PUBLIC-INTAKE` followed by a zero byte,
  a one-byte protocol version (`0x01`), then the fields below in this exact
  order. Each variable-length byte string is preceded by its unsigned
  32-bit big-endian byte length. Timestamps are unsigned 64-bit big-endian
  integer Unix seconds. The nonce is exactly 32 raw bytes and is length-framed
  like other byte strings.

  1. key identifier (UTF-8)
  2. deployment environment identifier (UTF-8; exact allowlisted value)
  3. immutable protocol flow ID (UTF-8)
  4. mapped persisted source (UTF-8)
  5. versioned network hash (exactly 32 raw digest bytes)
  6. normalized-email hash (exactly 32 raw digest bytes)
  7. payload SHA-256 digest (exactly 32 raw digest bytes)
  8. issued-at timestamp (`iat`)
  9. expiry timestamp (`exp`)
  10. 32-byte nonce

  The HMAC input is the complete frame. The wire assertion has exactly these
  fields: `v`, `kid`, `env`, `flow`, `source`, `network_sha256`,
  `email_sha256`, `payload_sha256`, `nonce`, `iat`, `exp`, and `sig`. Hashes
  are exactly 32 raw bytes in the frame and exactly 64 lowercase hexadecimal
  characters in the JSON envelope. Reject unknown or duplicate fields,
  incorrect types, missing fields, and oversized encodings.

  The server-to-RPC call carries the validated payload and this signed
  assertion; it has no separate caller-supplied network-hash or email-hash
  parameter. The Netlify signer derives `network_sha256` only from the
  verified platform address and derives `email_sha256` and
  `payload_sha256` from the exact validated request. It includes all three
  values in the signed assertion and does not return the assertion to the
  browser or offer a public signing operation.

  The database verifier recomputes `email_sha256` and `payload_sha256` from
  the RPC payload and fixed wrapper mapping, then requires exact equality
  with the signed envelope values. It accepts `network_sha256` only after
  successfully verifying the HMAC over that value and all other bound
  fields; it must never accept an unsigned network-hash argument. The
  verifier cannot independently observe Netlify's socket context, so this
  design explicitly trusts only the signer whose platform-IP source passes
  the ingress spoof-resistance gate. Direct anonymous RPC callers cannot
  obtain a valid assertion from a signer endpoint.

- Reject unknown protocol versions, unknown or inactive key identifiers,
  wrong environment, unsupported flow/source pairs, invalid lengths, extra
  ambiguous encodings, and noncanonical base64url. Key rotation must use
  explicit key identifiers and overlap only for a documented short
  verification period; it must not fall back across environments.

This framing fixes byte order, field order, domain separation, version,
length-prefix width, timestamp representation, nonce size, payload-hash size,
and MAC representation. Before implementation, the protocol registry must
freeze the network/email hash byte representation and canonical payload
encoding described below. Do not ship with unresolved fields or rely on
language default serialization.

### Canonical payload and schema reconciliation

Canonical payload bytes must be derived from an explicit, versioned field map
for each flow. The map must state the exact field names, types, ordering or
canonical serialization rule, Unicode treatment, numeric representation,
array ordering, and whether each optional field is absent, empty, or null.
Absent and explicit `null` must not collapse unless the active schema
explicitly defines them as equivalent. Unknown fields must be rejected rather
than ignored. The signed payload and the payload inserted by the database
must be the same validated semantic values.

Do **not** invent or infer the final TypeScript serialization from this
document. Reconcile the maps against the active contracts in
`src/lib/inquiries.functions.ts`, `src/lib/backup-assessment.functions.ts`,
and `src/lib/inquiry-schema.ts`; record any other active schema used by the
assessment handler. Confirm actual Zod parsing, trimming, optional-field,
array, and number behavior. The existing contract description to reconcile
includes:

- Inquiry: `name`, `email`, `businessName`, optional `website`, `message`,
  `serviceInterest`, `company`, and `elapsedMs`; service values include
  `CODE`, `SHIELD`, `SIGNAL`, `SYSTEM`, and `General Inquiry`.
- Backup assessment: `name`, `email`, `businessName`, optional `website`,
  ten `{ area, question, score }` answers, total `score`, literal
  `consent: true`, `company`, and `elapsedMs`.

These descriptions are not a substitute for checking the active schemas.
Specify a protocol version change if canonicalization semantics change.

Provide independently generated cross-language test vectors for both flows:
canonical input fields and bytes, all frame bytes in hex, key bytes in a
non-production test fixture, expected MAC bytes and wire encoding, plus
negative vectors for absent-vs-null, changed field/order/number encoding,
unknown keys, and wrong flow/source/environment/key. Review vectors
independently before using any implementation. No production secret or
credential belongs in test vectors.

### Freshness, replay, and clock requirements

The verifier captures exactly one database verification timestamp `T` for
each assertion check and uses that same value for all comparisons. Interpret
`T`, `iat`, and `exp` as integer Unix seconds. Accept only if all of these
inequalities hold:

- `iat <= T + 30`
- `exp > T`
- `exp > iat`
- `exp - iat <= 120`

Consequently, an assertion expiring exactly at `T` is rejected. The maximum
assertion lifetime is 120 seconds and future-issued time allowance is 30
seconds. Fail closed if database clock health or signer/database clock
agreement is outside the explicitly approved tolerance; alert operationally
without logging secrets, payloads, or raw addresses. A nonce can be consumed
once only, including under concurrent replay attempts. A nonce uniqueness
constraint alone does not provide rate-limit serialization.

### Constant-time comparison blocker

The target database's support for a suitable constant-time MAC comparison is
unverified. Do not implement or approve the verifier until an independently
reviewed demonstration establishes a supported primitive and its behavior on
the actual target database/runtime. Ordinary equality, string comparison, or
an undocumented timing assumption is not acceptable. If a suitable primitive
cannot be demonstrated, stop and evaluate a separate verifier service with
an explicitly reviewed trust boundary; do not weaken the comparison.

## 5. Component, role, and secret boundaries

Keep the following responsibilities separate and document actual ownership
and grants before implementation:

1. **Signer:** a server-only Netlify component. It accepts only the verified
   platform address and validated flow payload, normalizes them according to
   the frozen protocol, and signs the assertion. It exposes no signing
   endpoint or signing oracle to browsers or callers.
2. **Public wrapper:** the only public-intake database entry points executable
   by `anon`.
   Each narrowly scoped `SECURITY DEFINER` wrapper is owned by a non-login,
   `NOBYPASSRLS` `intake_entry` role with no inquiry-table privileges. It fixes
   the protocol-flow/source pair and may execute only the private submission
   routine. `intake_entry` receives only the private-schema usage and helper
   execution needed for that call; it receives no table, verifier, or
   secret-access privileges. `anon` does not receive `EXECUTE` on private
   helpers, the verifier, or secret-access functions. The private schema
   remains excluded from the Data API exposed-schema list.
3. **Limited intake role:** a separate non-login, `NOBYPASSRLS` `intake_writer`
   role owns the private submission routine. It can write only approved
   inquiry columns and minimal hashed counter events under explicit RLS and
   policy controls. The `intake_entry` role receives `EXECUTE` on that routine;
   `anon` does not. The writer has no membership escalation, no inquiry
   `SELECT`, `UPDATE`, or `DELETE`, and cannot set source, workflow, ownership,
   or other internal fields except the fixed source supplied by the wrapper.
4. **Dedicated verifier owner:** a distinct, least-privilege non-login,
   `NOBYPASSRLS` `intake_verifier` role owns assertion-verification logic. The
   `intake_writer` role may execute only the verifier function; the verifier
   has no access to `public.inquiries` and returns only a narrow verified
   result required by the intake transaction. It does not expose a signing
   oracle, the HMAC key, raw payload, or inquiry records.
5. **Secret accessor:** a separate, fixed-ID, narrow accessor for the
   verifier's single required key/version material, with no arbitrary secret
   lookup or general Vault access. Only the verifier role may execute it; the
   verifier must not have broad secret-storage privileges.

### Staging key provisioning and rotation

The staging signer and verifier must use the same 32-byte key for one explicit
key identifier, but keep separate access paths:

- The Netlify staging signer reads a server-only branch-scoped setting such as
  `INTAKE_HMAC_KEY` plus `INTAKE_HMAC_KID`. The secret is limited to the
  approved staging branch and server-side function/runtime scopes. It is
  never a `VITE_` variable, build-time browser value, response field, or
  repository value.
- The database verifier obtains the matching staging key only through its
  reviewed fixed-ID Vault accessor. The accessor accepts no user-selected
  secret identifier and returns no other Vault record. The Netlify signer
  cannot call the database accessor; the database does not receive a
  broad-scope Netlify credential.
- A trusted operator generates one 32-byte key using an approved CSPRNG and
  provisions the identical value into the two restricted stores through
  their secret-management controls. Do not copy it through source code,
  logs, screenshots, chat, shell history, or ordinary database query results.
  Record only the non-secret key ID, environment, activation time, and
  rotation event in audit metadata.
- Before activation, verify that the staging signer key ID matches the
  verifier's explicitly allowlisted staging key ID. A missing key, unknown
  key ID, or mismatch fails closed; neither component may fall back to a
  Production key or another environment.
- For routine rotation, provision the new key and key ID in the verifier's
  restricted store and staging signer first. Activate signing with the new
  key ID only after both sides confirm it is available. The verifier may
  accept the old and new staging IDs only during a documented overlap of at
  most 180 seconds: 120 seconds of maximum assertion lifetime, 30 seconds of
  future skew, and 30 seconds for in-flight request drain. Then remove the
  old key from both stores. Rollback may use the old key only during that
  same bounded overlap. For suspected compromise, revoke the affected key
  and fail closed rather than extending overlap.

These are design requirements only. The key must not be generated,
provisioned, rotated, or read as part of this document task. Actual Netlify
scope controls, Vault ownership/ACLs, secure provisioning procedures, and
rotation observability remain independent-review gates.

The actual Vault owner/ACL access path and whether a fixed-ID narrow accessor
can be safely granted under Supabase-managed privileges are **unresolved**.
Verify them against the actual Supabase-managed roles, ownership, and ACLs;
do not assume that a proposed role can own/access Vault objects or invoke
their functions. If these privileges cannot be independently established,
stop and revise the architecture rather than broadening grants.

Revoke default/public execution where appropriate. Public callers must not
reach private functions through schema exposure or grants. Do not grant
`anon` execution on a private helper as a shortcut for an invoker wrapper.
Ensure the public wrapper and each definer function use a fixed safe search
path and schema-qualified object references. The limited intake path must not
own `public.inquiries`, bypass RLS, or gain broader rights to make the flow
work.

Return only generic client failures for invalid assertions, rate rejection,
replay, or internal verifier errors. Logs must not contain secrets, MACs,
nonces, assertion payloads, submitted payloads, raw IPs, email addresses, or
database exception details. Operational telemetry may record a generic
failure category and correlation metadata that is not sensitive. Fail closed
without revealing which signature field or secret check failed.

## 6. Acceptance matrix

Every row is a required future test in an approved isolated environment. The
status of every test in this matrix is **NOT RUN**.

| Area | Test and required outcome | Status |
|---|---|---|
| Header spoofing/conflicts | Through the actual deployed ingress and handler, vary forged/conflicting `cf-connecting-ip`, `x-real-ip`, `x-forwarded-for`, and any client-supplied platform-address header. The verified platform context identity must remain server-derived; forwarded headers must not influence the signed identity. This proves ingress sanitization rather than merely adapter mapping. | NOT RUN |
| Missing/invalid IP and normalization | Missing, malformed, ambiguous, or unsupported platform IP must fail closed; no `unknown` bucket or forwarded-header fallback is permitted. Equivalent IPv6 text forms and IPv4-mapped IPv6 normalize to the same address-family/packed-address input and network hash. | NOT RUN |
| Signed identity binding | The signed assertion must carry the network, normalized-email, and payload digests. Altering any digest without a valid MAC is rejected. The verifier independently recomputes email and payload digests from the request and compares them with the signed claims. No unsigned network/email-hash parameter is accepted. | NOT RUN |
| Cross-flow network limit | With one verified network identity and unique emails, alternate both flows. Requests share one network counter; changing flow cannot create another bucket. | NOT RUN |
| Shared email limit | Use the same normalized email across both flows and distinct verified network identities. Both flows consume one email bucket using the reconciled normalization. | NOT RUN |
| Network concurrency | From an isolated state, submit at least eight concurrent valid requests with one verified network key and distinct emails. No more than the approved threshold (expected three, subject to runtime confirmation) may commit. Counter events and inquiry inserts must be atomic. | NOT RUN |
| Email concurrency | Submit at least eight concurrent valid requests with one normalized email and distinct verified network identities. No more than the approved threshold may commit. | NOT RUN |
| Lock derivation | Independent signer/verifier test vectors produce identical shared network/email keys and lock inputs; the network lock input has no flow component. Verify deterministic ordering and that the same logical key cannot map to different lock IDs. | NOT RUN |
| Cutover/backfill | Verify the old handlers are quiesced and drained; prove eligible legacy 1-hour IP and 24-hour email history is backfilled without claiming unverified legacy IP equivalence. If trusted IP mapping or email history is not safely reconciled, verify intake stays closed for the full 24-hour fallback interval. | NOT RUN |
| Payload mutation | Alter any signed payload field, optional-field presence, null/empty distinction, array item/order, score, or canonical encoding after signing. Verification or schema validation must reject it; no inquiry or counter event commits. | NOT RUN |
| Binding mismatches | Independently alter flow, mapped source, environment, and key identifier/key version. Each mismatch is denied; no cross-flow, cross-source, cross-environment, or key-fallback acceptance. | NOT RUN |
| Bad MAC | Invalid, truncated, noncanonical, or mismatching MAC is denied generically and does not change counters or inquiry rows. | NOT RUN |
| Nonce replay | Replay the same valid assertion serially and concurrently. At most one transaction may consume it and insert; all others are generic denials with no partial state. | NOT RUN |
| Freshness boundaries | Test exact boundary values for all four inequalities, including `iat = T + 30` acceptance when otherwise valid, `iat > T + 30` rejection, `exp = T` rejection, `exp = iat` rejection, and lifetime exactly 120 versus greater than 120 seconds. Use one captured `T` per verification. | NOT RUN |
| Clock health | Inject or simulate clock-health failure only in a controlled test environment. Verification fails closed and emits no secret or payload data. | NOT RUN |
| Vault ACL/accessor | Independently inspect actual Supabase-managed ownership and ACLs. Confirm only the dedicated verifier path can invoke a fixed-ID narrow accessor, and it cannot enumerate/read other secrets. If unsupported, stop. | NOT RUN |
| Key provisioning/rotation | Confirm the staging signer and verifier allow the same staging key ID without exposing key material. Exercise new-key activation, the maximum 180-second overlap, old-key retirement, mismatch failure, and no cross-environment fallback. | NOT RUN |
| Constant-time primitive | Independently demonstrate the supported target-database primitive and its use for the full MAC comparison. If not demonstrable, no database verifier implementation is approved; evaluate a separate verifier service. | NOT RUN |
| Roles, privileges, and RLS | Confirm the wrapper, intake role, verifier owner, and secret accessor have the specified non-login/`NOBYPASSRLS` properties, no unintended role memberships, no broad inquiry reads/writes, no `anon` private-helper execution, and only the intended public wrapper grants. Confirm private schema is not Data API exposed. | NOT RUN |
| Generic failures/logging | For invalid signature, replay, bad binding, stale assertion, missing IP, quota rejection, Vault failure, and internal errors, confirm generic client responses and absence of secrets, payloads, raw IPs, email, MAC, nonce, or detailed verifier errors in logs. | NOT RUN |
| Owner dashboard | Sign in as the allowlisted owner and verify existing dashboard read/update works under existing RLS. Verify a non-admin authenticated user remains unable to read or update inquiry rows. No dashboard grants or policies change. | NOT RUN |

Testing requires separate approval, an isolated dataset, a documented cleanup
path, and a reviewed test signer. Do not run these tests as part of this
documentation task.

## 7. Go/no-go conditions and references

No implementation may proceed until independent review closes, at minimum:

- proof of the deployed Netlify address source's spoof resistance and handler
  access;
- exact source/flow mappings, rate thresholds, email normalization, and
  canonical payload field maps reconciled to active schemas;
- a continuity plan for existing one-hour IP and 24-hour email history,
  including the closed-intake fallback if hashes cannot be mapped;
- verified transaction isolation and concurrent quota behavior;
- an independently demonstrated constant-time comparison primitive or an
  approved separate verifier-service design;
- verified Supabase-managed Vault ownership/ACLs and a safe fixed-ID narrow
  accessor;
- reviewed role ownership, grants, RLS behavior, generic failure handling,
  cross-language vectors, and the full acceptance matrix.

Until then, this specification is pending independent review and grants **no
implementation authorization**. It makes no claim of live staging validation,
Production readiness, deployment, or successful acceptance testing.

### Source references

- Active standard inquiry handler and request contract:
  `src/lib/inquiries.functions.ts`
- Active backup-assessment handler and request contract:
  `src/lib/backup-assessment.functions.ts`
- Shared inquiry schema:
  `src/lib/inquiry-schema.ts`
- Existing grants and policies:
  `drizzle/migrations/0000_migration.sql` and
  `drizzle/migrations/0001_harden_inquiry_and_role_grants.sql`
- Supabase database function security:
  <https://supabase.com/docs/guides/database/functions>
- Supabase API request information and exposed schemas:
  <https://supabase.com/docs/guides/api/securing-your-api>
