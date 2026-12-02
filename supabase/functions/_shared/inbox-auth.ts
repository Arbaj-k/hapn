export type InboxAuthResult =
  | { ok: true; userId: string | null }
  | { ok: false };

/** Resolve guest/anonymous-key requests or validate a supplied user access token. */
export async function resolveInboxUserId(
  authorization: string,
  anonKey: string,
  getUser: (accessToken: string) => Promise<{ user: { id: string } | null; error: unknown | null }>,
): Promise<InboxAuthResult> {
  // Only an actually absent header is a guest request. A malformed supplied
  // credential must never silently downgrade to guest access.
  if (authorization === "") return { ok: true, userId: null };

  const match = /^Bearer\s+(\S+)$/i.exec(authorization);
  if (!match) return { ok: false };

  const bearer = match[1];
  if (bearer === anonKey) return { ok: true, userId: null };

  try {
    const { user, error } = await getUser(bearer);
    if (error || !user || typeof user.id !== "string" || !user.id || user.id.trim() !== user.id) {
      return { ok: false };
    }
    return { ok: true, userId: user.id };
  } catch {
    // Auth/network/runtime failures must fail closed, never escape into guest access.
    return { ok: false };
  }
}
