import { useEffect, useState } from "react";
import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/invite/accept")({
  validateSearch: (search: Record<string, unknown>) => ({
    token: typeof search.token === "string" ? search.token : "",
  }),
  head: () => ({
    meta: [
      { title: "Accept Invitation — CH Business Services" },
      { name: "robots", content: "noindex, nofollow" },
    ],
  }),
  component: AcceptDeliveryInvitation,
});

function AcceptDeliveryInvitation() {
  const { token } = Route.useSearch();
  const { user } = Route.useRouteContext();
  const navigate = useNavigate();
  const [state, setState] = useState<"working" | "success" | "error">("working");
  const [message, setMessage] = useState("Verifying your invitation…");

  useEffect(() => {
    let active = true;
    if (!token) {
      setState("error");
      setMessage("This invitation link is missing its invitation token.");
      return;
    }

    supabase.rpc("delivery_accept_invitation", { p_token: token }).then(({ error }) => {
      if (!active) return;
      if (error) {
        setState("error");
        setMessage(error.message || "This invitation could not be accepted.");
        return;
      }
      setState("success");
      setMessage(`Invitation accepted for ${user.email ?? "your account"}.`);
    });

    return () => {
      active = false;
    };
  }, [token, user.email]);

  return (
    <main className="flex min-h-screen items-center justify-center bg-muted px-5 py-12">
      <section className="w-full max-w-lg border bg-background p-8">
        <p className="eyebrow text-muted-foreground">CH Business Services</p>
        <h1 className="display mt-3 text-3xl">
          {state === "success"
            ? "You're all set."
            : state === "error"
              ? "Invitation issue"
              : "Accept invitation"}
        </h1>
        <p role="status" className="mt-4 text-sm leading-relaxed text-muted-foreground">
          {message}
        </p>
        {state === "success" && (
          <Button className="mt-6" onClick={() => navigate({ to: "/portal", replace: true })}>
            Continue to your workspace
          </Button>
        )}
        {state === "error" && (
          <Button
            className="mt-6"
            variant="outline"
            onClick={() => navigate({ to: "/auth", replace: true })}
          >
            Return to sign in
          </Button>
        )}
      </section>
    </main>
  );
}
