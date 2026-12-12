export type InboxAuthResult =
  | { ok: true; userId: string | null }
  | { ok: false };

/** Resolve guest/anonymous-key requests or validate a supplied user access token. */
export async function resolveInboxUserId(
  authorization: string,
  anonKey: string,
  getUser: (accessToken: string) => Promise<{ user: { id: string } | null; error: unknown | null }>,
): Promise<InboxAuthResult> {
  const bearer = authorization.replace(/^Bearer\s+/i, "");
  if (!bearer || bearer === anonKey) return { ok: true, userId: null };
  const { user, error } = await getUser(bearer);
  if (error || !user || typeof user.id !== "string" || !user.id) return { ok: false };
  return { ok: true, userId: user.id };
}
