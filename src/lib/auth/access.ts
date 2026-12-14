export type TenantRole =
  "owner" | "team_member" | "contractor" | "client_admin" | "client_contributor" | "client_billing";
export type Membership = { organization_id: string; role: TenantRole; is_ch_internal: boolean };
export type RouteAccess = { dashboard: boolean; workspace: boolean; portal: boolean };
export const deniedAccess: RouteAccess = { dashboard: false, workspace: false, portal: false };
export function routeAccess(
  platformAdmin: boolean,
  memberships: Membership[],
  chStaff: boolean,
): RouteAccess {
  return {
    dashboard: platformAdmin,
    workspace: chStaff,
    portal: memberships.some(
      (m) =>
        !m.is_ch_internal &&
        ["owner", "contractor", "client_admin", "client_contributor", "client_billing"].includes(
          m.role,
        ),
    ),
  };
}
export function accessHome(access: RouteAccess): "/dashboard" | "/workspace" | "/portal" | null {
  if (access.dashboard) return "/dashboard";
  if (access.workspace) return "/workspace";
  if (access.portal) return "/portal";
  return null;
}
export class AccessError extends Error {
  constructor(public readonly statusCode: 401 | 403) {
    super(
      statusCode === 401
        ? "Sign in again to continue."
        : "Access is not available for this account.",
    );
    this.name = "AccessError";
  }
}
export function assertVerifiedClaims(
  claims: { sub?: string; exp?: number; role?: string },
  now = Date.now(),
): string {
  if (!claims.sub || !claims.exp || claims.exp * 1000 <= now || claims.role !== "authenticated")
    throw new AccessError(401);
  return claims.sub;
}
export function assertProjectScope(
  membership: Membership | undefined,
  organizationId: string,
  assignedRole: string | null,
): void {
  if (!membership || membership.organization_id !== organizationId) throw new AccessError(403);
  if (["owner", "team_member", "client_admin"].includes(membership.role)) return;
  if (
    ["contractor", "client_contributor"].includes(membership.role) &&
    assignedRole === membership.role
  )
    return;
  throw new AccessError(403);
}
