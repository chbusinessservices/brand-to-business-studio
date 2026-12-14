#!/usr/bin/env node
// TEMPORARY — GET-only probe for the staging IP diagnostic (src/lib/ip-diagnostic.ts).
// Usage: node scripts/ip-diagnostic-probe.mjs https://<deploy-id>--brand-to-business-studio.netlify.app
// Sends only GET /?__ip_diag=1 with documentation-range (RFC 5737) header values. Never POSTs.
// The output is the server's redacted boolean report plus the response x-nf-request-id.

const base = process.argv[2];
if (!base || !/^https:\/\/[a-z0-9-]+--brand-to-business-studio\.netlify\.app\/?$/.test(base)) {
  console.error("Pass a deploy-preview or deploy permalink URL for brand-to-business-studio.");
  process.exit(1);
}

const probes = [
  { name: "baseline (no forged headers)", headers: {} },
  {
    name: "x-nf-client-connection-ip only",
    headers: { "x-nf-client-connection-ip": "192.0.2.10" },
  },
  { name: "cf-connecting-ip only", headers: { "cf-connecting-ip": "198.51.100.20" } },
  { name: "x-real-ip only", headers: { "x-real-ip": "203.0.113.30" } },
  { name: "x-forwarded-for only", headers: { "x-forwarded-for": "203.0.113.40, 198.51.100.41" } },
  {
    name: "all four, conflicting",
    headers: {
      "x-nf-client-connection-ip": "192.0.2.10",
      "cf-connecting-ip": "198.51.100.20",
      "x-real-ip": "203.0.113.30",
      "x-forwarded-for": "203.0.113.40, 198.51.100.41",
    },
  },
];

const url = new URL("/?__ip_diag=1", base).toString();
for (const probe of probes) {
  const res = await fetch(url, { method: "GET", headers: probe.headers, redirect: "manual" });
  const body = await res.text();
  let report;
  try {
    report = JSON.parse(body);
  } catch {
    report = { nonJsonBody: true, contentType: res.headers.get("content-type") };
  }
  console.log(
    JSON.stringify(
      {
        probe: probe.name,
        status: res.status,
        responseRequestId: res.headers.get("x-nf-request-id"),
        report,
      },
      null,
      2,
    ),
  );
}
