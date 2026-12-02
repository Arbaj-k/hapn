export type InboxPayload = {
  p_idempotency_key: string;
  p_college_id: string | null;
  p_first_name: string;
  p_last_name: string;
  p_email: string;
  p_phone: string | null;
  p_message: string;
  p_source_type: "message" | "event_report" | "campus_post_report";
  p_source_id: string | null;
  p_source_label: string | null;
};
export type InboxPayloadResult =
  | { ok: true; payload: InboxPayload }
  | { ok: false; error: string };

const ALLOWED_KEYS = new Set([
  "p_idempotency_key", "p_college_id", "p_first_name", "p_last_name", "p_email", "p_phone",
  "p_message", "p_source_type", "p_source_id", "p_source_label",
]);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function optionalText(value: unknown, max: number): string | null | undefined {
  if (value === undefined || value === null || value === "") return null;
  if (typeof value !== "string") return undefined;
  const normalized = value.trim();
  return normalized.length <= max ? normalized || null : undefined;
}

/** Strictly project untrusted JSON onto the RPC contract before privileged use. */
export function parseInboxPayload(input: Record<string, unknown>): InboxPayloadResult {
  if (Object.keys(input).some((key) => !ALLOWED_KEYS.has(key))) {
    return { ok: false, error: "The request contains unsupported fields." };
  }
  const idempotencyKey = optionalText(input.p_idempotency_key, 36);
  const first = optionalText(input.p_first_name, 60);
  const last = optionalText(input.p_last_name, 60);
  const email = optionalText(input.p_email, 254);
  const phone = optionalText(input.p_phone, 22);
  const message = optionalText(input.p_message, 5000);
  const college = optionalText(input.p_college_id, 36);
  const sourceId = optionalText(input.p_source_id, 36);
  const sourceLabel = optionalText(input.p_source_label, 160);
  const sourceType = input.p_source_type === undefined ? "message" : input.p_source_type;

  if (!idempotencyKey || !UUID.test(idempotencyKey)) return { ok: false, error: "A valid submission key is required." };
  if (!first || !last || !email || !message ||
      first.length > 60 || last.length > 60 || email.length > 254 ||
      message.length < 5 || message.length > 5000) {
    return { ok: false, error: "Please check the required contact details and message." };
  }
  if (phone === undefined || college === undefined || sourceId === undefined || sourceLabel === undefined) {
    return { ok: false, error: "One or more optional fields are invalid." };
  }
  if (college !== null && !UUID.test(college)) return { ok: false, error: "Choose a valid college." };
  if (sourceId !== null && !UUID.test(sourceId)) return { ok: false, error: "The source reference is invalid." };
  if (typeof sourceType !== "string" ||
      !["message", "event_report", "campus_post_report"].includes(sourceType)) {
    return { ok: false, error: "Invalid message type." };
  }
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return { ok: false, error: "Enter a valid email address." };
  }
  return {
    ok: true,
    payload: {
      p_idempotency_key: idempotencyKey,
      p_college_id: college, p_first_name: first, p_last_name: last,
      p_email: email.toLowerCase(), p_phone: phone, p_message: message,
      p_source_type: sourceType as InboxPayload["p_source_type"],
      p_source_id: sourceId, p_source_label: sourceLabel,
    },
  };
}
