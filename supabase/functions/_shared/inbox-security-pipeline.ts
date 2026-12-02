import type { InboxAuthResult } from "./inbox-auth.ts";

export type InboxSecurityResult<T> =
  | { kind: "turnstile-unavailable" }
  | { kind: "turnstile-rejected" }
  | { kind: "auth-rejected" }
  | { kind: "rpc-unavailable" }
  | { kind: "submitted"; data: T; error: unknown | null };

/** Enforce the security order: Turnstile, optional user auth, then privileged submission. */
export async function runInboxSecurityPipeline<T>(
  verifyTurnstile: () => Promise<"valid" | "rejected" | "unavailable">,
  resolveUser: () => Promise<InboxAuthResult>,
  submitPrivileged: (userId: string | null) => Promise<{ data: T; error: unknown | null }>,
): Promise<InboxSecurityResult<T>> {
  const challenge = await verifyTurnstile();
  if (challenge === "unavailable") return { kind: "turnstile-unavailable" };
  if (challenge !== "valid") return { kind: "turnstile-rejected" };

  const auth = await resolveUser();
  if (!auth.ok) return { kind: "auth-rejected" };
  if (
    typeof auth.userId !== "string" && auth.userId !== null ||
    typeof auth.userId === "string" &&
      (!auth.userId.length || auth.userId.trim() !== auth.userId)
  ) {
    return { kind: "auth-rejected" };
  }

  try {
    const result = await submitPrivileged(auth.userId);
    return { kind: "submitted", data: result.data, error: result.error };
  } catch {
    // Network failures and request timeouts are unavailable, not successful submissions.
    return { kind: "rpc-unavailable" };
  }
}
