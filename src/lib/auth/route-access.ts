import type { QueryClient } from "@tanstack/react-query";
import { getRouteAccess } from "./access.functions";
import { deniedAccess, type RouteAccess } from "./access";

// Navigation is UX only; the endpoint verifies the bearer independently.
export async function loadRouteAccess(queryClient: QueryClient): Promise<RouteAccess> {
  try {
    return await getRouteAccess();
  } catch {
    await queryClient.cancelQueries();
    queryClient.clear();
    return { ...deniedAccess };
  }
}
