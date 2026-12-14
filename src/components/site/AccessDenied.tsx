import { Link, useNavigate } from "@tanstack/react-router";
import { useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { signOutAndClear } from "@/lib/auth/session";
import { Button } from "@/components/ui/button";

export function AccessDenied() {
  const qc = useQueryClient();
  const navigate = useNavigate();
  const [error, setError] = useState(false);
  return (
    <main className="mx-auto max-w-lg px-5 py-16">
      <h1 className="display text-3xl">Access unavailable</h1>
      <p className="mt-4">
        This account does not have access to this area, or access could not be verified. Contact CH
        if you need help.
      </p>
      <div className="mt-6 flex gap-4">
        <Link to="/">View website</Link>
        <Button
          variant="outline"
          onClick={async () => {
            if (await signOutAndClear(qc, supabase.auth))
              await navigate({ to: "/auth", replace: true });
            else setError(true);
          }}
        >
          Sign out
        </Button>
      </div>
      {error && (
        <p role="alert" className="mt-4">
          Sign-out could not be completed. Please try again.
        </p>
      )}
    </main>
  );
}
