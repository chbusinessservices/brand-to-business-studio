import { createServerFn } from "@tanstack/react-start";
import { setResponseHeader } from "@tanstack/react-start/server";
import type { SupabaseClient } from "@supabase/supabase-js";
import { requireFreshAuth } from "./access.middleware";

// No caller-provided identity or tenant. The client only receives UX eligibility.
export const getRouteAccess = createServerFn({ method: "GET" })
  .middleware([requireFreshAuth])
  .handler(async ({ context }) => {
    setResponseHeader("Cache-Control", "private, no-store");
    const { readRouteAccess } = await import("./access.server");
    return readRouteAccess(context.supabase as unknown as SupabaseClient, context.userId);
  });
