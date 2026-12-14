import { QueryClient } from "@tanstack/react-query";
import type { SupabaseClient, User } from "@supabase/supabase-js";
import { describe, expect, it, vi } from "vitest";
import { AccessError, assertVerifiedClaims, accessHome, routeAccess } from "@/lib/auth/access";
import {
  freshIdentity,
  readRouteAccess,
  requirePlatformAdmin,
  requireProjectScope,
} from "@/lib/auth/access.server";
import { signOutAndClear, syncAuthTransition } from "@/lib/auth/session";
const id = "11111111-1111-4111-8111-111111111111";
const claims = { sub: id, exp: Math.floor(Date.now() / 1000) + 3600, role: "authenticated" };
const user = { id, is_anonymous: false } as User;
function fakeDb(results: Record<string, { data: unknown; error: unknown }>) {
  const calls: Array<[string, string, unknown]> = [];
  const db = {
    from: (table: string) => {
      const result = results[table] ?? { data: null, error: new Error("Unavailable") };
      const chain: any = {
        select: (s: string) => {
          calls.push([table, "select", s]);
          return chain;
        },
        eq: (k: string, v: unknown) => {
          calls.push([table, k, v]);
          return chain;
        },
        maybeSingle: () => Promise.resolve(result),
        then: (resolve: (v: typeof result) => unknown) => Promise.resolve(result).then(resolve),
      };
      return chain;
    },
    rpc: (name: string, args: unknown) => {
      calls.push([name, "args", args]);
      return Promise.resolve(results[name] ?? { data: null, error: new Error("Unavailable") });
    },
  } as unknown as SupabaseClient;
  return { db, calls };
}
const ok = (data: unknown) => ({ data, error: null });
describe("verified identity", () => {
  it("rejects missing and expired claims", () => {
    expect(() => assertVerifiedClaims({})).toThrow(AccessError);
    expect(() => assertVerifiedClaims({ ...claims, exp: 1 })).toThrow(AccessError);
  });
  it("requires fresh matching Auth identity", async () => {
    const getUser = vi.fn().mockResolvedValue({ data: { user }, error: null });
    expect(await freshIdentity({ getUser }, claims)).toBe(user);
    await expect(
      freshIdentity(
        {
          getUser: vi
            .fn()
            .mockResolvedValue({ data: { user: { ...user, id: "other" } }, error: null }),
        },
        claims,
      ),
    ).rejects.toMatchObject({ statusCode: 401 });
    await expect(
      freshIdentity({ getUser: vi.fn().mockRejectedValue(new Error("offline")) }, claims),
    ).rejects.toMatchObject({ statusCode: 401 });
  });
});
describe("route separation", () => {
  const tenantOwner = {
    organization_id: "client-org",
    role: "owner" as const,
    is_ch_internal: false,
  };
  const staffOwner = { organization_id: "ch-org", role: "owner" as const, is_ch_internal: true };
  it("keeps platform admin, CH workspace, and tenant portal independent", () => {
    expect(routeAccess(true, [], false)).toEqual({
      dashboard: true,
      workspace: false,
      portal: false,
    });
    expect(routeAccess(false, [tenantOwner], false)).toEqual({
      dashboard: false,
      workspace: false,
      portal: true,
    });
    expect(routeAccess(false, [staffOwner], true)).toEqual({
      dashboard: false,
      workspace: true,
      portal: false,
    });
    expect(routeAccess(false, [], false)).toEqual({
      dashboard: false,
      workspace: false,
      portal: false,
    });
    expect(accessHome(routeAccess(false, [], false))).toBeNull();
  });
  it("reads only the verified subject and fails closed for tenant data", async () => {
    const { db, calls } = fakeDb({
      user_roles: ok(null),
      organization_memberships: ok([
        {
          organization_id: "client-org",
          role: "client_admin",
          organizations: { is_ch_internal: false },
        },
      ]),
      is_ch_internal_staff: ok(false),
    });
    expect(await readRouteAccess(db, id)).toEqual({
      dashboard: false,
      workspace: false,
      portal: true,
    });
    expect(calls).toContainEqual(["user_roles", "user_id", id]);
    expect(calls).toContainEqual(["organization_memberships", "user_id", id]);
  });
  it("requires the canonical admin row", async () => {
    const { db } = fakeDb({ user_roles: ok(null) });
    await expect(requirePlatformAdmin(db, id)).rejects.toMatchObject({ statusCode: 403 });
  });
});
describe("project scope", () => {
  it("uses the JWT-bound DB helper", async () => {
    const { db, calls } = fakeDb({
      has_scoped_project_access: ok(true),
      projects: ok({ id: "p", organization_id: "org-a" }),
    });
    await expect(requireProjectScope(db, id, "p")).resolves.toEqual({
      id: "p",
      organization_id: "org-a",
    });
    expect(calls).toContainEqual(["has_scoped_project_access", "args", { uid: id, pid: "p" }]);
  });
  it("denies cross-tenant or unassigned projects", async () => {
    const { db } = fakeDb({ has_scoped_project_access: ok(false) });
    await expect(requireProjectScope(db, id, "p")).rejects.toMatchObject({ statusCode: 403 });
  });
});
describe("session hygiene", () => {
  it("clears private cache before signout", async () => {
    const qc = new QueryClient();
    qc.setQueryData(["private"], "secret");
    const signOut = vi.fn(async () => {
      expect(qc.getQueryData(["private"])).toBeUndefined();
      return { error: null };
    });
    expect(await signOutAndClear(qc, { signOut })).toBe(true);
    expect(qc.getQueryCache().getAll()).toHaveLength(0);
  });
  it("falls back to local signout and fails closed", async () => {
    const qc = new QueryClient();
    const signOut = vi
      .fn()
      .mockResolvedValueOnce({ error: new Error("offline") })
      .mockResolvedValueOnce({ error: null });
    expect(await signOutAndClear(qc, { signOut })).toBe(true);
    const fail = vi.fn().mockRejectedValue(new Error("offline"));
    expect(await signOutAndClear(qc, { signOut: fail })).toBe(false);
  });
  it("clears cache on signout and account switch", async () => {
    const qc = new QueryClient();
    qc.setQueryData(["private"], "secret");
    const invalidate = vi.fn();
    await syncAuthTransition(qc, invalidate, "SIGNED_OUT", id, null);
    expect(qc.getQueryCache().getAll()).toHaveLength(0);
    await syncAuthTransition(qc, invalidate, "SIGNED_IN", id, "other");
    expect(qc.getQueryCache().getAll()).toHaveLength(0);
  });
});
