import { createServerFn } from "@tanstack/react-start";
import { getRequestIP } from "@tanstack/react-start/server";
import {
  checkSpamSignals,
  inquirySubmissionSchema,
  isRateLimited,
  normalizeWebsite,
} from "./inquiry-schema";

export type SubmitInquiryResult =
  | { ok: true; id: string }
  | { ok: false; code: "rate_limited" | "rejected" | "server_error"; message: string };

async function sha256Hex(value: string): Promise<string> {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/**
 * Public inquiry submission. Validates input, checks spam signals and rate limits,
 * then stores the inquiry. Success is only reported after the row is stored.
 */
export const submitInquiry = createServerFn({ method: "POST" })
  .validator((data: unknown) => inquirySubmissionSchema.parse(data))
  .handler(async ({ data }): Promise<SubmitInquiryResult> => {
    const spam = checkSpamSignals({ company: data.company, elapsedMs: data.elapsedMs });
    if (!spam.allowed) {
      console.warn(`[inquiry] rejected by spam check: ${spam.reason}`);
      return {
        ok: false,
        code: "rejected",
        message:
          "We couldn't accept this submission. Please wait a moment and try again, or email us directly.",
      };
    }

    const { supabaseAdmin } = await import("@/integrations/supabase/client.server");

    // Default getRequestIP() resolves Netlify's edge-provided client address. Do not
    // opt into x-forwarded-for or read caller-controlled forwarding headers.
    const trustedIp = getRequestIP() ?? "unknown";
    const ipHash = await sha256Hex(`ch-public-intake:${trustedIp}`);
    // Include legacy prefixes during the transition so correctly keyed recent records
    // remain part of the rolling limit. New rows always use the shared namespace.
    const legacyIpHashes = await Promise.all([
      sha256Hex(`ch-inquiry:${trustedIp}`),
      sha256Hex(`ch-backup-check:${trustedIp}`),
    ]);
    const rateLimitIpHashes = [ipHash, ...legacyIpHashes];
    const email = data.email.toLowerCase();
    const hourAgo = new Date(Date.now() - 60 * 60 * 1000).toISOString();
    const dayAgo = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();

    // Request at most one row while retaining the exact total and any API error body.
    const [ipCount, emailCount] = await Promise.all([
      supabaseAdmin
        .from("inquiries")
        .select("id", { count: "exact" })
        .limit(1)
        .in("ip_hash", rateLimitIpHashes)
        .gte("created_at", hourAgo),
      supabaseAdmin
        .from("inquiries")
        .select("id", { count: "exact" })
        .limit(1)
        .ilike("email", email)
        .gte("created_at", dayAgo),
    ]);

    if (ipCount.error || emailCount.error) {
      const url = process.env.SUPABASE_URL ?? "";
      const key = process.env.SUPABASE_SERVICE_ROLE_KEY ?? "";
      const format = key.startsWith("sb_secret_")
        ? "secret"
        : key.startsWith("sb_publishable_")
          ? "publishable"
          : /^eyJ[\w-]+\.[\w-]+\.[\w-]+$/.test(key)
            ? "legacy-jwt"
            : "unrecognized";
      console.error("[inquiry] rate-limit lookup failed", {
        error: ipCount.error ?? emailCount.error,
        status: ipCount.error ? ipCount.status : emailCount.status,
        project: /^https:\/\/([a-z]{20})\.supabase\.co\/?$/.exec(url)?.[1] ?? "unrecognized",
        credentialFormat: format,
        credentialWhitespace: /\s/.test(key),
      });
      return {
        ok: false,
        code: "server_error",
        message: "Something went wrong on our side. Your inquiry was not saved—please try again.",
      };
    }

    if (isRateLimited({ ipLastHour: ipCount.count ?? 0, emailLastDay: emailCount.count ?? 0 })) {
      return {
        ok: false,
        code: "rate_limited",
        message:
          "We've already received several inquiries from you recently. Please email or call us directly instead.",
      };
    }

    const { data: row, error } = await supabaseAdmin
      .from("inquiries")
      .insert({
        name: data.name,
        email,
        business_name: data.businessName,
        website: normalizeWebsite(data.website),
        message: data.message,
        service_interest: data.serviceInterest ?? [],
        source: "website",
        ip_hash: ipHash,
        // No verified sending domain yet, so no owner email is attempted.
        notification_status: "not_configured",
      })
      .select("id")
      .single();

    if (error || !row) {
      console.error("[inquiry] insert failed", error);
      return {
        ok: false,
        code: "server_error",
        message: "Something went wrong on our side. Your inquiry was not saved—please try again.",
      };
    }

    return { ok: true, id: row.id };
  });
