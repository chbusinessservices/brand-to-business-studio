// TEMPORARY — covers src/lib/ip-diagnostic.ts. Delete together with that file.
import { describe, expect, it } from "vitest";
import { buildIpDiagnosticReport, isIpDiagnosticRequest } from "@/lib/ip-diagnostic";

const PREVIEW = "https://deploy-preview-1--brand-to-business-studio.netlify.app";

const forged = {
  "x-nf-client-connection-ip": "192.0.2.10",
  "cf-connecting-ip": "198.51.100.20",
  "x-real-ip": "203.0.113.30",
  "x-forwarded-for": "203.0.113.40, 198.51.100.41",
};

describe("ip diagnostic gate", () => {
  it("runs only for GET / with __ip_diag=1 on a non-production host", () => {
    expect(isIpDiagnosticRequest(new Request(`${PREVIEW}/?__ip_diag=1`))).toBe(true);
    expect(isIpDiagnosticRequest(new Request(`${PREVIEW}/`))).toBe(false);
    expect(isIpDiagnosticRequest(new Request(`${PREVIEW}/?__ip_diag=0`))).toBe(false);
    expect(isIpDiagnosticRequest(new Request(`${PREVIEW}/contact?__ip_diag=1`))).toBe(false);
    expect(
      isIpDiagnosticRequest(new Request(`${PREVIEW}/?__ip_diag=1`, { method: "POST", body: "x" })),
    ).toBe(false);
    for (const host of [
      "chbusinessservices.pro",
      "www.chbusinessservices.pro",
      "brand-to-business-studio.netlify.app",
      "main--brand-to-business-studio.netlify.app",
    ]) {
      expect(isIpDiagnosticRequest(new Request(`https://${host}/?__ip_diag=1`))).toBe(false);
    }
  });
});

describe("ip diagnostic report", () => {
  it("never contains an IP value or a full header value", () => {
    const request = new Request(`${PREVIEW}/?__ip_diag=1`, { headers: forged });
    (request as Request & { ip?: string }).ip = "192.0.2.10";
    const report = buildIpDiagnosticReport({
      request,
      getRequestIP: () => "192.0.2.10",
      getRequestIPWithXff: () => "203.0.113.40",
      getRequest: () => request,
    });
    const text = JSON.stringify(report);
    expect(text).not.toMatch(/\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}/);
    expect(text).not.toContain(forged["x-forwarded-for"]);

    expect(report.resolvedEqualsHeader["request.ip"]?.["x-nf-client-connection-ip"]).toBe(true);
    expect(report.resolvedEqualsHeader["request.ip"]?.["cf-connecting-ip"]).toBe(false);
    expect(report.intakeHeaderPrecedence.chosenHeaderName).toBe("cf-connecting-ip");
    expect(report.intakeHeaderPrecedence.chosenEqualsRequestIp).toBe(false);
    expect(report.xForwardedForEntryCount).toBe(2);
  });
});
