import { createServerFn } from "@tanstack/react-start";
import { getRequestIP } from "@tanstack/react-start/server";
import { z } from "zod";

const submissionSchema = z
  .object({
    name: z.string().trim().min(2).max(100),
    email: z.string().trim().email().max(255),
    businessName: z.string().trim().min(1).max(150),
    website: z.string().trim().max(255).optional().default(""),
    answers: z
      .array(
        z.object({
          area: z.string().min(1).max(100),
          question: z.string().min(1).max(300),
          score: z.number().int().min(1).max(5),
        }),
      )
      .length(10),
    score: z.number().int().min(10).max(50),
    consent: z.literal(true),
    company: z.string().max(200).optional().default(""),
    elapsedMs: z.number().int().min(3000).max(86400000),
  })
  .refine((data) => data.answers.reduce((sum, answer) => sum + answer.score, 0) === data.score, {
    message: "Assessment score must match the submitted answers.",
    path: ["score"],
  });

async function hash(value: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

export type AssessmentSubmitResult =
  | { ok: true; id: string }
  | { ok: false; code: "rejected" | "rate_limited" | "server_error"; message: string };

export const submitBackupAssessment = createServerFn({ method: "POST" })
  .validator((data: unknown) => submissionSchema.parse(data))
  .handler(async ({ data }): Promise<AssessmentSubmitResult> => {
    if (data.company.trim()) {
      return {
        ok: false,
        code: "rejected",
        message: "We couldn't accept this submission. Please try again.",
      };
    }

    const { supabaseAdmin } = await import("@/integrations/supabase/client.server");
    // Use the same trusted source and hash namespace as general inquiries. Never
    // derive the rate-limit identity from caller-controlled forwarding headers.
    const trustedIp = getRequestIP() ?? "unknown";
    const ipHash = await hash(`ch-public-intake:${trustedIp}`);
    // Include legacy prefixes during the transition so correctly keyed recent records
    // remain part of the rolling limit. New rows always use the shared namespace.
    const legacyIpHashes = await Promise.all([
      hash(`ch-inquiry:${trustedIp}`),
      hash(`ch-backup-check:${trustedIp}`),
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
      console.error("[backup-check] rate-limit lookup failed", ipCount.error ?? emailCount.error);
      return {
        ok: false,
        code: "server_error",
        message: "We couldn't save your assessment. Please try again or contact CH directly.",
      };
    }
    if ((ipCount.count ?? 0) >= 3 || (emailCount.count ?? 0) >= 3) {
      return {
        ok: false,
        code: "rate_limited",
        message: "We've received several recent submissions. Please contact CH directly for help.",
      };
    }

    const website = data.website.trim()
      ? /^https?:\/\//i.test(data.website.trim())
        ? data.website.trim()
        : `https://${data.website.trim()}`
      : null;
    const message = [
      "BUSINESS BACKUP CHECK — SELF-REPORTED ASSESSMENT",
      `Total score: ${data.score}/50`,
      "Interpretation: a reflection prompt, not an audit or validated benchmark.",
      "",
      ...data.answers.map((a) => `${a.area} — ${a.score}/5\n${a.question}`),
      "",
      "Privacy consent: accepted for CH to receive and respond to this assessment request.",
    ].join("\n");

    const { data: row, error } = await supabaseAdmin
      .from("inquiries")
      .insert({
        name: data.name,
        email,
        business_name: data.businessName,
        website,
        message,
        service_interest: ["Business Backup Check"],
        source: "business_backup_check",
        ip_hash: ipHash,
        notification_status: "not_configured",
      })
      .select("id")
      .single();

    if (error || !row) {
      console.error("[backup-check] insert failed", error);
      return {
        ok: false,
        code: "server_error",
        message: "We couldn't save your assessment. Please try again or contact CH directly.",
      };
    }
    return { ok: true, id: row.id };
  });
