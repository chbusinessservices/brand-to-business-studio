import type { QueryClient } from "@tanstack/react-query";

type SignOutAuth = { signOut: (options?: { scope: "local" }) => Promise<{ error: unknown }> };
export async function signOutAndClear(
  queryClient: QueryClient,
  auth: SignOutAuth,
): Promise<boolean> {
  await queryClient.cancelQueries();
  queryClient.clear();
  try {
    const result = await auth.signOut();
    if (!result.error) return true;
    return !(await auth.signOut({ scope: "local" })).error;
  } catch {
    try {
      return !(await auth.signOut({ scope: "local" })).error;
    } catch {
      return false;
    }
  } finally {
    queryClient.clear();
  }
}

export async function syncAuthTransition(
  queryClient: QueryClient,
  invalidateRouter: () => unknown,
  event: string,
  previousId: string | null,
  nextId: string | null,
): Promise<void> {
  if (event !== "SIGNED_IN" && event !== "SIGNED_OUT" && event !== "USER_UPDATED") return;
  if (event === "SIGNED_OUT" || previousId !== nextId) {
    await queryClient.cancelQueries();
    queryClient.clear();
  }
  await invalidateRouter();
  if (event !== "SIGNED_OUT") await queryClient.invalidateQueries();
}
