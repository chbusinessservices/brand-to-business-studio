import { createMiddleware } from "@tanstack/react-start";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";
import { supabase } from "@/integrations/supabase/client";
import { AccessError } from "./access";

export const requireFreshAuth = createMiddleware({ type: "function" })
  .middleware([requireSupabaseAuth])
  .client(async ({ next }) => {
    // Server-function RPCs do not inherit Supabase's local-storage bearer token.
    // Attach the current token explicitly; the server independently verifies it.
    const { data: identity, error: identityError } = await supabase.auth.getUser();
    const { data: session, error: sessionError } = await supabase.auth.getSession();
    if (identityError || !identity.user || sessionError || !session.session?.access_token) {
      throw new AccessError(401);
    }
    return next({
      headers: { Authorization: `Bearer ${session.session.access_token}` },
    });
  })
  .server(async ({ context, next }) => {
    const { freshIdentity } = await import("./access.server");
    const user = await freshIdentity(context.supabase.auth, context.claims);
    return next({ context: { verifiedUser: { id: user.id }, userId: user.id } });
  });
