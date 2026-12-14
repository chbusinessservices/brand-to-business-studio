import { createStart, createCsrfMiddleware, createMiddleware } from "@tanstack/react-start";
import { getRequest, getRequestIP } from "@tanstack/react-start/server";

import { renderErrorPage } from "./lib/error-page";
import { attachSupabaseAuth } from "@/integrations/supabase/auth-attacher";

const errorMiddleware = createMiddleware().server(async ({ next }) => {
  try {
    return await next();
  } catch (error) {
    if (error != null && typeof error === "object" && "statusCode" in error) {
      throw error;
    }
    console.error(error);
    return new Response(renderErrorPage(), {
      status: 500,
      headers: { "content-type": "text/html; charset=utf-8" },
    });
  }
});

// TEMPORARY — STAGING-ONLY IP DIAGNOSTIC (see src/lib/ip-diagnostic.ts). Every request other
// than `GET /?__ip_diag=1` on a non-production host goes straight to next() untouched. Remove
// this middleware and its array entry below once the investigation is closed.
const ipDiagnosticMiddleware = createMiddleware().server(async ({ next, request }) => {
  if (request.method !== "GET" || !request.url.includes("__ip_diag=")) {
    return next();
  }
  const diag = await import("./lib/ip-diagnostic");
  if (!diag.isIpDiagnosticRequest(request)) return next();
  const report = diag.buildIpDiagnosticReport({
    request,
    getRequestIP: () => getRequestIP(),
    getRequestIPWithXff: () => getRequestIP({ xForwardedFor: true }),
    getRequest: () => getRequest(),
  });
  console.log(`[ip-diag TEMPORARY] ${JSON.stringify(report)}`);
  return diag.ipDiagnosticResponse(report);
});

// Start installs this automatically when src/start.ts is absent; defining the
// file opts out, so re-add it explicitly to keep server functions protected
// from cross-site requests.
const csrfMiddleware = createCsrfMiddleware({
  filter: (ctx) => ctx.handlerType === "serverFn",
});

// requestMiddleware runs on every request; functionMiddleware only on server functions, where
// client sendContext is unvalidated input. Append to these arrays, never replace them.
// Enabling Lovable Cloud adds functionMiddleware: [attachSupabaseAuth], the bearer token that
// requireSupabaseAuth server functions need. Add it by hand only if Lovable Cloud or a
// user-managed Supabase project is connected, no middleware here sets Authorization, and the
// project did not intentionally replace it.
export const startInstance = createStart(() => ({
  functionMiddleware: [attachSupabaseAuth],
  requestMiddleware: [errorMiddleware, csrfMiddleware, ipDiagnosticMiddleware],
}));
