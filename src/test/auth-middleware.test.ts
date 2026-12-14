import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  header: null as string | null,
  getClaims: vi.fn(),
  getUser: vi.fn(),
  getSession: vi.fn(),
}));
type TestMiddleware = {
  execute: (
    context: Record<string, unknown>,
    next: (context: Record<string, unknown>) => Promise<unknown>,
  ) => Promise<unknown>;
};

vi.mock("@tanstack/react-start", () => ({
  createMiddleware: () => {
    let parents: TestMiddleware[] = [];
    let clientHandler:
      | ((input: {
          context: Record<string, unknown>;
          next: (options?: { headers?: Record<string, string> }) => Promise<unknown>;
        }) => Promise<unknown>)
      | undefined;
    const builder: any = {
      middleware: (items: TestMiddleware[]) => {
        parents = items;
        return builder;
      },
      client: (handler: typeof clientHandler) => {
        clientHandler = handler;
        return builder;
      },
      server: (
        handler: (input: {
          context: Record<string, unknown>;
          next: (input: { context: Record<string, unknown> }) => Promise<unknown>;
        }) => Promise<unknown>,
      ): TestMiddleware => ({
        execute: async (context, next) => {
          const runServer = async () => {
            const run = async (
              index: number,
              current: Record<string, unknown>,
            ): Promise<unknown> => {
              const parent = parents[index];
              if (parent) return parent.execute(current, (updated) => run(index + 1, updated));
              return handler({
                context: current,
                next: ({ context: addition }) => next({ ...current, ...addition }),
              });
            };
            return run(0, context);
          };
          if (!clientHandler) return runServer();
          return clientHandler({
            context,
            next: async (options) => {
              if (options?.headers?.Authorization) mocks.header = options.headers.Authorization;
              return runServer();
            },
          });
        },
      }),
    };
    return builder;
  },
}));
vi.mock("@tanstack/react-start/server", () => ({
  getRequest: () => ({ headers: { get: () => mocks.header } }),
}));
vi.mock("@supabase/supabase-js", () => ({
  createClient: () => ({
    auth: { getClaims: mocks.getClaims, getUser: mocks.getUser, getSession: mocks.getSession },
  }),
}));
import { requireFreshAuth } from "@/lib/auth/access.middleware";
const middleware = requireFreshAuth as unknown as TestMiddleware;

beforeEach(() => {
  vi.stubEnv("SUPABASE_URL", "http://example.invalid");
  vi.stubEnv("SUPABASE_PUBLISHABLE_KEY", "sb_publishable_test_only");
  mocks.header = null;
  mocks.getClaims.mockReset().mockResolvedValue({
    data: {
      claims: {
        sub: "verified-user",
        exp: Math.floor(Date.now() / 1000) + 3600,
        role: "authenticated",
      },
    },
    error: null,
  });
  mocks.getUser
    .mockReset()
    .mockResolvedValue({
      data: { user: { id: "verified-user", is_anonymous: false } },
      error: null,
    });
  mocks.getSession
    .mockReset()
    .mockResolvedValue({
      data: { session: { access_token: "test.payload.signature" } },
      error: null,
    });
});

describe("Protected server middleware", () => {
  it("denies anonymous requests before reaching the handler", async () => {
    mocks.getUser.mockResolvedValue({ data: { user: null }, error: new Error("No session") });
    const next = vi.fn();
    await expect(middleware.execute({}, next)).rejects.toThrow();
    expect(next).not.toHaveBeenCalled();
    expect(mocks.getClaims).not.toHaveBeenCalled();
  });
  it("denies malformed bearer tokens", async () => {
    mocks.getSession.mockResolvedValue({
      data: { session: { access_token: "malformed" } },
      error: null,
    });
    const next = vi.fn();
    await expect(middleware.execute({}, next)).rejects.toThrow();
    expect(next).not.toHaveBeenCalled();
    expect(mocks.getClaims).not.toHaveBeenCalled();
  });
  it("denies a cryptographic verification failure", async () => {
    mocks.getClaims.mockResolvedValue({ data: null, error: new Error("Invalid signature") });
    const next = vi.fn();
    await expect(middleware.execute({}, next)).rejects.toThrow();
    expect(next).not.toHaveBeenCalled();
    expect(mocks.getClaims).toHaveBeenCalledOnce();
  });
  it("denies expired verified claims", async () => {
    mocks.getClaims.mockResolvedValue({
      data: { claims: { sub: "verified-user", exp: 1, role: "authenticated" } },
      error: null,
    });
    const next = vi.fn();
    await expect(middleware.execute({}, next)).rejects.toMatchObject({ statusCode: 401 });
    expect(next).not.toHaveBeenCalled();
  });
  it("denies when the fresh Auth identity is rejected", async () => {
    mocks.getUser.mockResolvedValue({
      data: { user: null },
      error: new Error("Identity no longer valid"),
    });
    const next = vi.fn();
    await expect(middleware.execute({}, next)).rejects.toThrow();
    expect(next).not.toHaveBeenCalled();
  });
  it("attaches the current bearer token and overwrites a client-supplied identity", async () => {
    const next = vi.fn().mockResolvedValue("ok");
    await expect(
      middleware.execute({ userId: "forged", verifiedUser: { id: "forged" } }, next),
    ).resolves.toBe("ok");
    expect(mocks.header).toBe("Bearer test.payload.signature");
    expect(next).toHaveBeenCalledWith(
      expect.objectContaining({ userId: "verified-user", verifiedUser: { id: "verified-user" } }),
    );
    expect(mocks.getClaims).toHaveBeenCalledOnce();
    expect(mocks.getUser).toHaveBeenCalledTimes(2);
    expect(mocks.getSession).toHaveBeenCalledOnce();
  });
});
