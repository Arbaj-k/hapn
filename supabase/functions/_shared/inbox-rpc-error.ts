export type InboxRpcFailure = { status: 400 | 429; message: string };

const SAFE_VALIDATION_PATTERNS = [
  /^Enter your first name\.$/,
  /^Enter your last name\.$/,
  /^Enter a valid email address\.$/,
  /^Enter a valid phone number\.$/,
  /^Message must contain 5 to 5000 characters\.$/,
  /^Invalid message type\.$/,
  /^The event could not be identified\.$/,
  /^The event could not be found\.$/,
  /^Event college does not match\.$/,
  /^The Campus Board post could not be identified\.$/,
  /^The Campus Board post could not be found\.$/,
  /^Post college does not match\.$/,
  /^Choose an active college\.$/,
  /^Invalid submitting account\.$/,
];

function getErrorMessage(error: unknown): string {
  if (!error || typeof error !== "object" || !("message" in error)) return "";
  const message = (error as { message?: unknown }).message;
  return typeof message === "string" ? message : "";
}

/** Convert database errors into a small, safe public response contract. */
export function classifyInboxRpcFailure(error: unknown): InboxRpcFailure {
  const message = getErrorMessage(error);
  if (/^Too many messages from (this email|this account)\. Please try again later\.$/.test(message)) {
    return { status: 429, message };
  }
  if (SAFE_VALIDATION_PATTERNS.some((pattern) => pattern.test(message))) {
    return { status: 400, message };
  }
  return {
    status: 400,
    message: "Could not submit your message. Please check your details and try again.",
  };
}
