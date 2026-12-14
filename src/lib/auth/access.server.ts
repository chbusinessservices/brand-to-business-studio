import type { SupabaseClient, User } from "@supabase/supabase-js";
import {
  AccessError,
  assertVerifiedClaims,
  routeAccess,
  type Membership,
  type RouteAccess,
} from "./access";
export async function freshIdentity(
  auth: { getUser: () => Promise<{ data: { user: User | null }; error: unknown }> },
  claims: { sub?: string; exp?: number; role?: string },
): Promise<User> {
  const id = assertVerifiedClaims(claims);
  try {
    const { data, error } = await auth.getUser();
    if (error || !data.user || data.user.id !== id || data.user.is_anonymous)
      throw new AccessError(401);
    return data.user;
  } catch {
    throw new AccessError(401);
  }
}
const roles = new Set([
  "owner",
  "team_member",
  "contractor",
  "client_admin",
  "client_contributor",
  "client_billing",
]);
function memberships(value: unknown): Membership[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap((item): Membership[] => {
    if (!item || typeof item !== "object") return [];
    const row = item as Record<string, unknown>;
    const org = row.organizations;
    if (
      typeof row.organization_id !== "string" ||
      typeof row.role !== "string" ||
      !roles.has(row.role) ||
      !org ||
      typeof org !== "object" ||
      typeof (org as Record<string, unknown>).is_ch_internal !== "boolean"
    )
      return [];
    return [
      {
        organization_id: row.organization_id,
        role: row.role as Membership["role"],
        is_ch_internal: (org as Record<string, unknown>).is_ch_internal as boolean,
      },
    ];
  });
}
export async function readRouteAccess(db: SupabaseClient, userId: string): Promise<RouteAccess> {
  const [admin, tenant, staff] = await Promise.all([
    db.from("user_roles").select("role").eq("user_id", userId).eq("role", "admin").maybeSingle(),
    db
      .from("organization_memberships")
      .select("organization_id, role, organizations!inner(is_ch_internal)")
      .eq("user_id", userId),
    db.rpc("is_ch_internal_staff", { uid: userId }),
  ]);
  return routeAccess(
    !admin.error && admin.data?.role === "admin",
    tenant.error ? [] : memberships(tenant.data),
    !staff.error && staff.data === true,
  );
}
export async function requirePlatformAdmin(db: SupabaseClient, userId: string): Promise<void> {
  const { data, error } = await db
    .from("user_roles")
    .select("role")
    .eq("user_id", userId)
    .eq("role", "admin")
    .maybeSingle();
  if (error || data?.role !== "admin") throw new AccessError(403);
}
export async function requireProjectScope(
  db: SupabaseClient,
  userId: string,
  projectId: string,
): Promise<{ id: string; organization_id: string }> {
  const scoped = await db.rpc("has_scoped_project_access", { uid: userId, pid: projectId });
  if (scoped.error || scoped.data !== true) throw new AccessError(403);
  const project = await db
    .from("projects")
    .select("id, organization_id")
    .eq("id", projectId)
    .maybeSingle();
  if (project.error || !project.data || typeof project.data.organization_id !== "string")
    throw new AccessError(403);
  return { id: projectId, organization_id: project.data.organization_id };
}
