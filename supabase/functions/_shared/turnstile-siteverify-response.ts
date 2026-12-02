import { isValidHapnTurnstileVerification } from "./turnstile-verification.ts";

export type TurnstileCheck =
  | { kind: "valid" }
  | { kind: "rejected" }
  | { kind: "unavailable" };

/** Classify Siteverify HTTP/JSON responses without leaking provider details. */
export async function classifyTurnstileResponse(response: Response): Promise<TurnstileCheck> {
  if (!response.ok) return { kind: "unavailable" };
  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    return { kind: "unavailable" };
  }
  if (!isValidHapnTurnstileVerification(payload)) return { kind: "rejected" };
  return { kind: "valid" };
}
