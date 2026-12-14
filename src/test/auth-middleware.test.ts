import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  header: "Bearer test.payload.signature" as string | null,
  getClaims: vi.fn(), getUser: vi.fn(),
}));
type TestMiddleware = { execute: (context: Record<string, unknown>, next: (context: Record<string, unknown>) => Promise<unknown>) => Promise<unknown> };
// Execute the actual application middleware callbacks with a fake transport/SDK.
// Never call any local, staging, or production Auth endpoint.
vi.mock("@tanstack/react-start", () => ({
  createMiddleware: () => {
    let parents: TestMiddleware[] = [];
    const builder = {
      middleware: (items: TestMiddleware[]) => { parents = items; return builder; },
      server: (handler: (input: { context: Record<string, unknown>; next: (input: { context: Record<string, unknown> }) => Promise<unknown> }) => Promise<unknown>): TestMiddleware => ({
        execute: async (context, next) => {
          const run = async (index: number, current: Record<string, unknown>): Promise<unknown> => {
            const parent = parents[index];
            if (parent) return parent.execute(current, (updated) => run(index + 1, updated));
            return handler({ context: current, next: ({ context: addition }) => next({ ...current, ...addition }) });
          };
          return run(0, context);
        },
      }),
    };
    return builder;
  },
}));
vi.mock("@tanstack/react-start/server", () => ({ getRequest: () => ({ headers: { get: () => mocks.header } }) }));
vi.mock("@supabase/supabase-js", () => ({ createClient: () => ({ auth: { getClaims: mocks.getClaims, getUser: mocks.getUser } }) }));
import { requireFreshAuth } from "@/lib/auth/access.middleware";
const middleware = requireFreshAuth as unknown as TestMiddleware;

beforeEach(() => {
  vi.stubEnv("SUPABASE_URL", "http://example.invalid");
  vi.stubEnv("SUPABASE_PUBLISHABLE_KEY", "sb_publishable_test_only");
  mocks.header = "Bearer test.payload.signature";
  mocks.getClaims.mockReset().mockResolvedValue({ data: { claims: { sub: "verified-user", exp: Math.floor(Date.now() / 1000) + 3600, role: "authenticated" } }, error: null });
  mocks.getUser.mockReset().mockResolvedValue({ data: { user: { id: "verified-user" } }, error: null });
});

describe("Protected server middleware", () => {
  it("denies anonymous requests before reaching the handler", async () => {
    mocks.header = null; const next = vi.fn();
    await expect(middleware.execute({}, next)).rejects.toThrow();
    expect(next).not.toHaveBeenCalled(); expect(mocks.getUser).not.toHaveBeenCalled();
  });
  it("denies malformed bearer tokens", async () => {
    mocks.header = "Bearer malformed"; const next = vi.fn();
    await expect(middleware.execute({}, next)).rejects.toThrow();
    expect(next).not.toHaveBeenCalled(); expect(mocks.getClaims).not.toHaveBeenCalled();
  });
  it("denies a cryptographic verification failure", async () => {
    mocks.getClaims.mockResolvedValue({ data: null, error: new Error("Invalid signature") }); const next = vi.fn();
    await expect(middleware.execute({}, next)).rejects.toThrow();
    expect(next).not.toHaveBeenCalled(); expect(mocks.getUser).not.toHaveBeenCalled();
  });
  it("denies expired verified claims", async () => {
    mocks.getClaims.mockResolvedValue({ data: { claims: { sub: "verified-user", exp: 1, role: "authenticated" } }, error: null });
    const next = vi.fn(); await expect(middleware.execute({}, next)).rejects.toMatchObject({ statusCode: 401 });
    expect(next).not.toHaveBeenCalled(); expect(mocks.getUser).not.toHaveBeenCalled();
  });
  it("denies when fresh Auth identity is rejected", async () => {
    mocks.getUser.mockResolvedValue({ data: { user: null }, error: new Error("Identity no longer valid") });
    const next = vi.fn(); await expect(middleware.execute({}, next)).rejects.toMatchObject({ statusCode: 401 });
    expect(next).not.toHaveBeenCalled();
  });
  it("overwrites a client-supplied identity with the verified subject", async () => {
    const next = vi.fn().mockResolvedValue("ok");
    await expect(middleware.execute({ userId: "forged", verifiedUser: { id: "forged" } }, next)).resolves.toBe("ok");
    expect(next).toHaveBeenCalledWith(expect.objectContaining({ userId: "verified-user", verifiedUser: { id: "verified-user" } }));
    expect(mocks.getClaims).toHaveBeenCalledOnce(); expect(mocks.getUser).toHaveBeenCalledOnce();
  });
});