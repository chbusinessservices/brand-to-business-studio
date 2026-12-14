import { useEffect, useState } from "react";
import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { Loader2 } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { AuthShell } from "@/components/site/AuthShell";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export const Route = createFileRoute("/reset-password")({
  ssr: false,
  head: () => ({
    meta: [
      { title: "Set a new password — CH Business Services" },
      { name: "description", content: "Choose a new password for your CH owner account." },
      { property: "og:title", content: "Set a new password — CH Business Services" },
      { property: "og:description", content: "Choose a new password for your CH owner account." },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary" },
      { name: "robots", content: "noindex, nofollow" },
    ],
  }),
  component: ResetPassword,
});

function ResetPassword() {
  const navigate = useNavigate();
  const [ready, setReady] = useState(false);
  const [password, setPassword] = useState("");
  const [confirm, setConfirm] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const isRecovery = window.location.hash.includes("type=recovery");
    const { data } = supabase.auth.onAuthStateChange((event) => {
      if (event === "PASSWORD_RECOVERY") setReady(true);
    });
    supabase.auth
      .getUser()
      .then(({ data: s, error }) => {
        if (!error && s.user && isRecovery) setReady(true);
      })
      .catch(() => setReady(false));
    return () => data.subscription.unsubscribe();
  }, []);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    if (!ready) return setError("Open a valid password reset link first.");
    if (password.length > 72) return setError("Use at most 72 characters.");
    if (password.length < 8) return setError("Use at least 8 characters.");
    if (password !== confirm) return setError("Passwords don't match.");
    setBusy(true);
    try {
      const { data, error: identityError } = await supabase.auth.getUser();
      if (identityError || !data.user) {
        setReady(false);
        return setError("This reset link is no longer available. Request another link.");
      }
      const { error } = await supabase.auth.updateUser({ password });
      if (error)
        return setError("Password could not be updated. Request a new reset link and try again.");
      await navigate({ to: "/auth", replace: true });
    } catch {
      setError("Password could not be updated. Please try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <AuthShell>
      <p className="eyebrow text-muted-foreground">CH Business Services</p>
      <h1 className="display mt-4 text-4xl">Set a new password</h1>
      {!ready ? (
        <p className="mt-6 text-muted-foreground">
          Open this page from the reset link in your email. If the link has expired, request a new
          one from the{" "}
          <a href="/auth" className="underline">
            sign-in page
          </a>
          .
        </p>
      ) : (
        <form onSubmit={onSubmit} noValidate className="mt-8 grid gap-5">
          <div className="grid gap-2">
            <Label htmlFor="pw">New password</Label>
            <Input
              id="pw"
              type="password"
              autoComplete="new-password"
              className="h-12 text-base"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="pw2">Confirm new password</Label>
            <Input
              id="pw2"
              type="password"
              autoComplete="new-password"
              className="h-12 text-base"
              value={confirm}
              onChange={(e) => setConfirm(e.target.value)}
            />
          </div>
          {error && (
            <p role="alert" className="text-sm text-destructive">
              {error}
            </p>
          )}
          <Button type="submit" size="xl" disabled={busy}>
            {busy && <Loader2 className="animate-spin" aria-hidden />} Save password
          </Button>
        </form>
      )}
    </AuthShell>
  );
}
