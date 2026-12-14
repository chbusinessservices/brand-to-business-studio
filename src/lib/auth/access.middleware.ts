import { createMiddleware } from "@tanstack/react-start";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

export const requireFreshAuth = createMiddleware({ type: "function" })
  .middleware([requireSupabaseAuth])
  .server(async ({ context, next }) => {
    const { freshIdentity } = await import("./access.server");
    const user = await freshIdentity(context.supabase.auth, context.claims);
    return next({ context: { verifiedUser: { id: user.id }, userId: user.id } });
  });