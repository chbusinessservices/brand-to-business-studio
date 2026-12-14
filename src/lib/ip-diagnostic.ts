/**
 * TEMPORARY — STAGING-ONLY IP DIAGNOSTIC. REMOVE AFTER THE INVESTIGATION.
 *
 * Proves which client-IP-related request metadata the Netlify (Nitro) → TanStack Start handler
 * receives. It runs only for `GET /?__ip_diag=1` on a non-production host. It reports
 * BOOLEANS ONLY (presence, availability, equality). It never logs, returns, stores or hashes an
 * IP address or a full header value.
 *
 * Removal: delete this file, delete src/test/ip-diagnostic.test.ts and
 * scripts/ip-diagnostic-probe.mjs, and remove `ipDiagnosticMiddleware` from src/start.ts.
 */

export const IP_DIAG_QUERY_PARAM = "__ip_diag";
const IP_DIAG_PATH = "/";

const CANDIDATE_HEADERS = [
  "x-nf-client-connection-ip",
  "cf-connecting-ip",
  "x-real-ip",
  "x-forwarded-for(first)",
] as const;
type CandidateHeader = (typeof CANDIDATE_HEADERS)[number];

// The production custom domain and the production branch subdomain never run the diagnostic.
const PRODUCTION_HOSTS = new Set([
  "chbusinessservices.pro",
  "www.chbusinessservices.pro",
  "brand-to-business-studio.netlify.app",
  "main--brand-to-business-studio.netlify.app",
]);

type NetlifyGlobalContext = {
  ip?: unknown;
  requestId?: unknown;
  deploy?: { context?: unknown };
};

function getNetlifyGlobalContext(): NetlifyGlobalContext | undefined {
  try {
    const netlify = (globalThis as { Netlify?: { context?: NetlifyGlobalContext | null } }).Netlify;
    return netlify?.context ?? undefined;
  } catch {
    return undefined;
  }
}

function isProductionContext(host: string): boolean {
  if (PRODUCTION_HOSTS.has(host.toLowerCase())) return true;
  const deployContext = getNetlifyGlobalContext()?.deploy?.context;
  if (deployContext === "production") return true;
  if (typeof process !== "undefined" && process.env?.["CONTEXT"] === "production") return true;
  return false;
}

/** True only for a harmless, explicitly marked diagnostic GET on a non-production host. */
export function isIpDiagnosticRequest(request: Request): boolean {
  if (request.method !== "GET") return false;
  let url: URL;
  try {
    url = new URL(request.url);
  } catch {
    return false;
  }
  if (url.pathname !== IP_DIAG_PATH) return false;
  if (url.searchParams.get(IP_DIAG_QUERY_PARAM) !== "1") return false;
  if (isProductionContext(url.hostname)) return false;
  return true;
}

function asIpString(value: unknown): string | undefined {
  return typeof value === "string" && value.trim() !== "" ? value.trim() : undefined;
}

// Documentation-only ranges (RFC 5737). A resolved IP in one of these can only come from a
// value the probe injected, because real clients never use them.
function inDocumentationRange(ip: string | undefined): boolean | null {
  if (!ip) return null;
  return /^(192\.0\.2|198\.51\.100|203\.0\.113)\.\d{1,3}$/.test(ip);
}

function eq(a: string | undefined, b: string | undefined): boolean | null {
  if (a === undefined || b === undefined) return null;
  return a === b;
}

export type IpDiagnosticInput = {
  request: Request;
  /** Result of TanStack/h3 getRequestIP(), or the error flag if it threw. */
  getRequestIP?: () => string | undefined;
  getRequestIPWithXff?: () => string | undefined;
  /** Result of TanStack getRequest(), to check it is the same object the middleware sees. */
  getRequest?: () => Request | undefined;
};

/** Builds the redacted report. Every leaf is a boolean, a header NAME, a count or null. */
export function buildIpDiagnosticReport(input: IpDiagnosticInput) {
  const { request } = input;
  const h = request.headers;

  const headerValues: Record<CandidateHeader, string | undefined> = {
    "x-nf-client-connection-ip": asIpString(h.get("x-nf-client-connection-ip")),
    "cf-connecting-ip": asIpString(h.get("cf-connecting-ip")),
    "x-real-ip": asIpString(h.get("x-real-ip")),
    "x-forwarded-for(first)": asIpString(h.get("x-forwarded-for")?.split(",")[0]),
  };
  const xffEntryCount = (h.get("x-forwarded-for") ?? "")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean).length;

  const safeCall = (fn?: () => string | undefined) => {
    if (!fn) return { available: false, threw: false, value: undefined as string | undefined };
    try {
      return { available: true, threw: false, value: asIpString(fn()) };
    } catch {
      return { available: true, threw: true, value: undefined as string | undefined };
    }
  };

  const h3Ip = safeCall(input.getRequestIP);
  const h3IpXff = safeCall(input.getRequestIPWithXff);
  const reqIpRaw = (request as Request & { ip?: unknown }).ip;
  const reqIp = asIpString(reqIpRaw);
  const reqContext = (request as Request & { context?: { clientAddress?: unknown } }).context;
  const clientAddress = asIpString(reqContext?.clientAddress);
  const netlifyCtx = getNetlifyGlobalContext();
  const netlifyCtxIp = asIpString(netlifyCtx?.ip);

  let sameRequestObject: boolean | null = null;
  try {
    if (input.getRequest) sameRequestObject = input.getRequest() === request;
  } catch {
    sameRequestObject = null;
  }

  // Replicates the header precedence that the intake server functions use today, reporting
  // only which header NAME would be chosen — no value.
  const intakeChosen: CandidateHeader | "unknown" = headerValues["cf-connecting-ip"]
    ? "cf-connecting-ip"
    : headerValues["x-real-ip"]
      ? "x-real-ip"
      : headerValues["x-forwarded-for(first)"]
        ? "x-forwarded-for(first)"
        : "unknown";
  const intakeValue = intakeChosen === "unknown" ? undefined : headerValues[intakeChosen];

  const resolved = {
    "getRequestIP()": h3Ip.value,
    "getRequestIP({xForwardedFor:true})": h3IpXff.value,
    "request.ip": reqIp,
    "request.context.clientAddress": clientAddress,
    "Netlify.context.ip": netlifyCtxIp,
  } as const;

  const equalsHeader: Record<string, Record<CandidateHeader, boolean | null>> = {};
  const inDocRange: Record<string, boolean | null> = {};
  for (const [name, value] of Object.entries(resolved)) {
    equalsHeader[name] = Object.fromEntries(
      CANDIDATE_HEADERS.map((hn) => [hn, eq(value, headerValues[hn])]),
    ) as Record<CandidateHeader, boolean | null>;
    inDocRange[name] = inDocumentationRange(value);
  }

  const requestUrl = new URL(request.url);
  const requestIdHeader = h.get("x-nf-request-id");

  return {
    diagnostic: "ip-diagnostic TEMPORARY (booleans only, no IP values)",
    method: request.method,
    path: requestUrl.pathname,
    // Netlify request IDs are opaque correlation IDs, not derived from the client IP.
    correlation: {
      xNfRequestIdPresent: requestIdHeader !== null,
      xNfRequestId:
        requestIdHeader && /^[A-Za-z0-9-]{1,64}$/.test(requestIdHeader) ? requestIdHeader : null,
      netlifyContextRequestIdMatchesHeader:
        typeof netlifyCtx?.requestId === "string" && requestIdHeader !== null
          ? netlifyCtx.requestId === requestIdHeader
          : null,
    },
    headerPresent: Object.fromEntries(
      CANDIDATE_HEADERS.map((hn) => [hn, headerValues[hn] !== undefined]),
    ),
    xForwardedForEntryCount: xffEntryCount,
    sourceAvailable: {
      "getRequestIP()": h3Ip.available && !h3Ip.threw,
      "getRequestIP()_threw": h3Ip.threw,
      "getRequestIP()_returnedValue": h3Ip.value !== undefined,
      "getRequestIP({xForwardedFor:true})_returnedValue": h3IpXff.value !== undefined,
      "request.ip_isOwnOrInheritedProperty": "ip" in request,
      "request.ip_returnedValue": reqIp !== undefined,
      "request.context_present": reqContext !== undefined,
      "request.context.clientAddress_returnedValue": clientAddress !== undefined,
      "globalThis.Netlify.context_present": netlifyCtx !== undefined,
      "Netlify.context.ip_returnedValue": netlifyCtxIp !== undefined,
      "getRequest()_isSameObjectAsMiddlewareRequest": sameRequestObject,
    },
    resolvedEqualsHeader: equalsHeader,
    resolvedInDocumentationRange: inDocRange,
    resolvedCrossChecks: {
      "getRequestIP()==Netlify.context.ip": eq(h3Ip.value, netlifyCtxIp),
      "request.ip==Netlify.context.ip": eq(reqIp, netlifyCtxIp),
      "getRequestIP()==request.ip": eq(h3Ip.value, reqIp),
    },
    intakeHeaderPrecedence: {
      chosenHeaderName: intakeChosen,
      chosenValueInDocumentationRange: inDocumentationRange(intakeValue),
      chosenEqualsNetlifyContextIp: eq(intakeValue, netlifyCtxIp),
      chosenEqualsRequestIp: eq(intakeValue, reqIp),
      chosenEqualsGetRequestIP: eq(intakeValue, h3Ip.value),
    },
  };
}

export type IpDiagnosticReport = ReturnType<typeof buildIpDiagnosticReport>;

export function ipDiagnosticResponse(report: IpDiagnosticReport): Response {
  return new Response(JSON.stringify(report, null, 2), {
    status: 200,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store, private",
      "x-robots-tag": "noindex",
    },
  });
}
