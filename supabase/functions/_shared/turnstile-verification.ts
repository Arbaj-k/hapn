export interface TurnstileVerification {
  success?: unknown;
  hostname?: unknown;
  action?: unknown;
}

/** Accept only successful tokens issued for Hapn's expected hostname and action. */
export function isValidHapnTurnstileVerification(value: unknown): value is TurnstileVerification {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const result = value as TurnstileVerification;
  return result.success === true
    && (result.hostname === "hapn.info" || result.hostname === "www.hapn.info")
    && result.action === "hapn_contact";
}
