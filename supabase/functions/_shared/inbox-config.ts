const REQUIRED_INBOX_CONFIG_KEYS = [
  "SUPABASE_URL",
  "SUPABASE_ANON_KEY",
  "SUPABASE_SERVICE_ROLE_KEY",
  "TURNSTILE_SECRET_KEY",
] as const;

/** Require every server-side inbox setting to be a non-empty, trimmed string. */
export function hasRequiredInboxConfiguration(
  values: Record<(typeof REQUIRED_INBOX_CONFIG_KEYS)[number], string | undefined>,
): boolean {
  return REQUIRED_INBOX_CONFIG_KEYS.every((key) => {
    const value = values[key];
    return typeof value === "string" && value.trim().length > 0;
  });
}
