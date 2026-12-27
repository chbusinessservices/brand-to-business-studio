import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { LogOut } from "lucide-react";
import { useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { loadRouteAccess } from "@/lib/auth/route-access";
import { signOutAndClear } from "@/lib/auth/session";
import { AccessDenied } from "@/components/site/AccessDenied";
import { Logo } from "@/components/site/Logo";
import { Button } from "@/components/ui/button";
import { DeliveryApp } from "@/components/delivery/DeliveryApp";

export const Route = createFileRoute("/_authenticated/workspace")({
  beforeLoad: async ({ context }) => ({ eligibility: await loadRouteAccess(context.queryClient) }),
  head: () => ({
    meta: [
      { title: "CH Internal Workspace — CH Business Services" },
      { name: "robots", content: "noindex, nofollow" },
    ],
  }),
  component: function WorkspaceRouteComponent() {
    const { eligibility } = Route.useRouteContext();
    return eligibility.workspace ? <InternalWorkspace /> : <AccessDenied />;
  },
});

function InternalWorkspace() {
  const { user, eligibility } = Route.useRouteContext();
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  async function signOut() {
    if (await signOutAndClear(queryClient, supabase.auth)) {
      await navigate({ to: "/auth", replace: true });
    } else {
      window.alert("Sign-out could not be completed. Please try again.");
    }
  }
  return (
    <div className="min-h-screen bg-muted">
      <header className="sticky top-0 z-30 border-b bg-background">
        <div className="mx-auto flex h-16 max-w-7xl items-center justify-between gap-4 px-5 md:px-8">
          <div className="flex items-center gap-4">
            <a href="/" aria-label="View website">
              <Logo variant="onLight" height={32} />
            </a>
            <span className="hidden h-6 w-px bg-border sm:block" />
            <span className="eyebrow hidden text-muted-foreground sm:block">
              CH Internal Workspace
            </span>
          </div>
          <div className="flex items-center gap-3">
            <a href="/command-center" className="hidden text-sm font-medium underline underline-offset-4 sm:inline">
              AI Command Center
            </a>
            {eligibility.dashboard && (
              <a href="/dashboard" className="hidden text-sm underline sm:inline">
                Inquiry pipeline
              </a>
            )}
            <span className="hidden max-w-[14rem] truncate text-sm text-muted-foreground md:block">
              {user.email}
            </span>
            <Button variant="outline" size="sm" className="h-10 px-3" onClick={signOut}>
              <LogOut aria-hidden /> Sign out
            </Button>
          </div>
        </div>
      </header>
      <main className="mx-auto max-w-7xl px-5 py-8 md:px-8 md:py-12">
        <DeliveryApp user={user} mode="internal" />
      </main>
    </div>
  );
}
