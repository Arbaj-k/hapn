const REQUIRED_INBOX_CONFIG_KEYS = [
  "SUPABASE_URL",
  "SUPABASE_ANON_KEY",
  "SUPABASE_SERVICE_ROLE_KEY",
  "TURNSTILE_SECRET_KEY",
] as const;

export type InboxConfiguration = Record<
  (typeof REQUIRED_INBOX_CONFIG_KEYS)[number],
  string
>;

export type InboxConfigurationInput = Record<
  (typeof REQUIRED_INBOX_CONFIG_KEYS)[number],
  string | undefined
>;

/** Require every server-side inbox setting to be a non-empty string. */
export function hasRequiredInboxConfiguration(
  values: InboxConfigurationInput,
): values is InboxConfiguration {
  return REQUIRED_INBOX_CONFIG_KEYS.every((key) => {
    const value = values[key];
    return typeof value === "string" && value.trim().length > 0;
  });
}
