import { createFileRoute, Link } from "@tanstack/react-router";
import { useCallback, useEffect, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/invite/accept")({
  head: () => ({
    meta: [
      { title: "Accept invitation — CH Business Services" },
      { name: "robots", content: "noindex, nofollow" },
    ],
  }),
  component: AcceptOrganizationInvitation,
});

function AcceptOrganizationInvitation() {
  const [token, setToken] = useState<string | null>(null);
  const [status, setStatus] = useState<
    "loading" | "needs-signin" | "accepted" | "invalid" | "error"
  >("loading");
  const [message, setMessage] = useState("");

  const accept = useCallback(async (value: string) => {
    setStatus("loading");
    setMessage("");
    try {
      const { data: identity, error: identityError } = await supabase.auth.getUser();
      if (identityError || !identity.user) {
        setStatus("needs-signin");
        return;
      }
      const { error } = await supabase.rpc("accept_organization_invitation", { p_token: value });
      if (error) {
        setStatus("error");
        setMessage(
          "This invitation could not be accepted. Confirm that you are signed in with the invited, verified email address and that the link has not expired or been used.",
        );
        return;
      }
      window.history.replaceState(null, "", window.location.pathname + window.location.search);
      setStatus("accepted");
    } catch {
      setStatus("error");
      setMessage("The invitation could not be verified. Please try again.");
    }
  }, []);

  useEffect(() => {
    const fragment = new URLSearchParams(window.location.hash.replace(/^#/, ""));
    const value = fragment.get("token");
    if (!value) {
      setStatus("invalid");
      setMessage("This invitation link is missing its token.");
      return;
    }
    setToken(value);
    void accept(value);
  }, [accept]);

  return (
    <main className="mx-auto max-w-lg px-5 py-16">
      <p className="eyebrow text-muted-foreground">CH Business Services</p>
      <h1 className="display mt-4 text-4xl">Organization invitation</h1>
      {status === "loading" && (
        <p className="mt-6 text-muted-foreground">Verifying your invitation…</p>
      )}
      {status === "needs-signin" && (
        <div className="mt-6 space-y-4">
          <p>
            Sign in with the invited email address in a separate tab, then return here and retry.
            The invitation link is single-use and should not be forwarded.
          </p>
          <a className="underline" href="/auth" target="_blank" rel="noopener noreferrer">
            Open sign-in in a new tab
          </a>
          {token && <Button onClick={() => void accept(token)}>I've signed in — retry</Button>}
        </div>
      )}
      {status === "accepted" && (
        <div className="mt-6 space-y-4">
          <p>Your invitation has been accepted. You can now access the organization portal.</p>
          <Link to="/portal" className="inline-flex underline">
            Open portal
          </Link>
        </div>
      )}
      {(status === "invalid" || status === "error") && (
        <div className="mt-6 space-y-4">
          <p role="alert" className="text-destructive">
            {message}
          </p>
          {token && (
            <Button variant="outline" onClick={() => void accept(token)}>
              Try again
            </Button>
          )}
          <Link to="/auth" className="underline">
            Sign in
          </Link>
        </div>
      )}
    </main>
  );
}
