import { useState } from "react";
import { createFileRoute, redirect, useNavigate } from "@tanstack/react-router";
import { Loader2, MailCheck } from "lucide-react";
import { z } from "zod";
import "@lovable.dev/cloud-auth-js/styles.css";
import { supabase } from "@/integrations/supabase/client";
import { lovable } from "@/integrations/lovable/index";
import { AuthShell, GoogleIcon } from "@/components/site/AuthShell";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

import { getRouteAccess } from "@/lib/auth/access.functions";
import { accessHome } from "@/lib/auth/access";
import { AccessDenied } from "@/components/site/AccessDenied";

async function deliveryHome() {
  return accessHome(await getRouteAccess());
}

export const Route = createFileRoute("/auth")({
  ssr: false,
  beforeLoad: async () => {
    const { data, error } = await supabase.auth.getUser();
    if (!error && data.user) {
      let home: Awaited<ReturnType<typeof deliveryHome>> = null;
      try {
        home = await deliveryHome();
      } catch {
        return { accessUnavailable: true };
      }
      if (home) throw redirect({ to: home });
      return { accessUnavailable: true };
    }
    return { accessUnavailable: false };
  },
  head: () => ({
    meta: [
      { title: "Sign in — CH Business Services" },
      {
        name: "description",
        content: "Sign in to your CH Business Services workspace or client portal.",
      },
      { property: "og:title", content: "Sign in — CH Business Services" },
      {
        property: "og:description",
        content: "Sign in to the CH Business Services owner workspace.",
      },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary" },
      { name: "robots", content: "noindex, nofollow" },
    ],
  }),
  component: function AuthRouteComponent() {
    const { accessUnavailable } = Route.useRouteContext();
    return accessUnavailable ? <AccessDenied /> : <AuthPage />;
  },
});

type Mode = "signin" | "signup" | "forgot";

const credsSchema = z.object({
  email: z.string().trim().email("Enter a valid email address").max(255),
  password: z.string().min(8, "Use at least 8 characters").max(72),
});

function AuthPage() {
  const navigate = useNavigate();
  const [mode, setMode] = useState<Mode>("signin");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  function switchMode(m: Mode) {
    setMode(m);
    setError(null);
    setNotice(null);
  }

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setNotice(null);

    if (mode === "forgot") {
      const parsed = z.string().trim().email().safeParse(email);
      if (!parsed.success) return setError("Enter a valid email address");
      setBusy(true);
      try {
        await supabase.auth.resetPasswordForEmail(parsed.data, {
          redirectTo: `${window.location.origin}/reset-password`,
        });
      } catch {
        /* Same feedback; do not disclose account existence. */
      } finally {
        setBusy(false);
      }
      return setNotice(
        "If an account exists and a reset is available, check your inbox for a reset link.",
      );
    }

    const parsed = credsSchema.safeParse({ email, password });
    if (!parsed.success) return setError(parsed.error.issues[0]?.message ?? "Check your details");

    setBusy(true);
    try {
      if (mode === "signin") {
        const { error } = await supabase.auth.signInWithPassword(parsed.data);
        if (error) return setError("Unable to sign in. Check your details and try again.");
        const { data, error: identityError } = await supabase.auth.getUser();
        if (identityError || !data.user)
          return setError("Sign-in could not be verified. Please try again.");
        const home = await deliveryHome();
        if (home) await navigate({ to: home, replace: true });
        else await navigate({ to: "/portal", replace: true });
      } else {
        // Identical feedback for existing accounts and new registrations.
        await supabase.auth.signUp({
          ...parsed.data,
          options: { emailRedirectTo: `${window.location.origin}/auth` },
        });
        setNotice(
          "If registration is available for this email, check your inbox for the next step. You can then sign in.",
        );
      }
    } catch {
      if (mode === "signup")
        setNotice(
          "If registration is available for this email, check your inbox for the next step. You can then sign in.",
        );
      else setError("Sign-in could not be completed. Please try again.");
    } finally {
      setBusy(false);
    }
  }

  async function oauth(provider: "google" | "lovable") {
    setError(null);
    setBusy(true);
    try {
      const result = await lovable.auth.signInWithOAuth(provider, {
        redirect_uri: `${window.location.origin}/auth`,
      });
      if (result.error) return setError("Sign-in could not be completed. Please try again.");
      if (result.redirected) return;
      const { data, error } = await supabase.auth.getUser();
      if (error || !data.user) return setError("Sign-in could not be verified. Please try again.");
      const home = await deliveryHome();
      await navigate({ to: home ?? "/portal", replace: true });
    } catch {
      setError("Sign-in could not be completed. Please try again.");
    } finally {
      setBusy(false);
    }
  }

  const title =
    mode === "signin"
      ? "Owner sign-in"
      : mode === "signup"
        ? "Create an account"
        : "Reset your password";

  return (
    <AuthShell>
      <p className="eyebrow text-muted-foreground">CH Business Services</p>
      <h1 className="display mt-4 text-4xl">{title}</h1>
      <p className="mt-3 text-muted-foreground">
        {mode === "forgot"
          ? "Enter your email and we'll send a link to set a new password."
          : "Sign in to access your CH workspace or your client project portal."}
      </p>

      {notice ? (
        <div role="status" className="mt-8 flex gap-3 border border-foreground p-5">
          <MailCheck className="mt-0.5 h-5 w-5 shrink-0" aria-hidden />
          <div>
            <p>{notice}</p>
            <button
              type="button"
              onClick={() => switchMode("signin")}
              className="link-underline mt-3 text-sm text-muted-foreground"
            >
              Back to sign in
            </button>
          </div>
        </div>
      ) : (
        <>
          {mode !== "forgot" && (
            <div className="mt-8 grid gap-3">
              <button
                type="button"
                disabled={busy}
                onClick={() => oauth("google")}
                className="flex h-12 w-full items-center justify-center gap-[10px] border border-[#747775] bg-[#FFFFFF] px-3 text-sm font-medium text-[#1F1F1F] transition-colors hover:bg-[#F7F7F7]"
              >
                <GoogleIcon />
                Continue with Google
              </button>
              <button
                type="button"
                className="lovable-auth-button h-12 w-full"
                disabled={busy}
                onClick={() => oauth("lovable")}
              >
                Continue with Lovable
              </button>
              <div className="my-3 flex items-center gap-3 text-xs text-muted-foreground">
                <span className="h-px flex-1 bg-border" /> or with email{" "}
                <span className="h-px flex-1 bg-border" />
              </div>
            </div>
          )}

          <form
            onSubmit={onSubmit}
            noValidate
            className={mode === "forgot" ? "mt-8 grid gap-5" : "grid gap-5"}
          >
            <div className="grid gap-2">
              <Label htmlFor="email">Email</Label>
              <Input
                id="email"
                type="email"
                autoComplete="email"
                className="h-12 text-base"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
              />
            </div>
            {mode !== "forgot" && (
              <div className="grid gap-2">
                <div className="flex items-center justify-between">
                  <Label htmlFor="password">Password</Label>
                  {mode === "signin" && (
                    <button
                      type="button"
                      onClick={() => switchMode("forgot")}
                      className="link-underline text-xs text-muted-foreground"
                    >
                      Forgot password?
                    </button>
                  )}
                </div>
                <Input
                  id="password"
                  type="password"
                  autoComplete={mode === "signin" ? "current-password" : "new-password"}
                  className="h-12 text-base"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                />
              </div>
            )}
            {error && (
              <p role="alert" className="text-sm text-destructive">
                {error}
              </p>
            )}
            <Button type="submit" size="xl" disabled={busy} className="w-full">
              {busy && <Loader2 className="animate-spin" aria-hidden />}
              {mode === "signin"
                ? "Sign in"
                : mode === "signup"
                  ? "Create account"
                  : "Send reset link"}
            </Button>
          </form>

          <p className="mt-6 text-sm text-muted-foreground">
            {mode === "signin" ? (
              <>
                No account yet?{" "}
                <button
                  type="button"
                  onClick={() => switchMode("signup")}
                  className="text-foreground underline"
                >
                  Create one
                </button>
              </>
            ) : (
              <>
                Already have an account?{" "}
                <button
                  type="button"
                  onClick={() => switchMode("signin")}
                  className="text-foreground underline"
                >
                  Sign in
                </button>
              </>
            )}
          </p>
        </>
      )}
    </AuthShell>
  );
}
