export type InboxBodyResult =
  | { ok: true; body: Record<string, unknown> }
  | { ok: false; status: 400 | 413; error: "Invalid request body." | "Request is too large." };

const MAX_INBOX_BODY_BYTES = 16000;
// Bound CPU work even when a peer streams an unbounded number of empty chunks.
const MAX_INBOX_BODY_CHUNKS = 32768;
const TYPED_ARRAY_BYTE_LENGTH_GETTER = Object.getOwnPropertyDescriptor(
  Object.getPrototypeOf(Uint8Array.prototype),
  "byteLength",
)?.get;

export async function readInboxJsonBody(stream: ReadableStream<Uint8Array> | null, maxBytes = MAX_INBOX_BODY_BYTES): Promise<InboxBodyResult> {
  if (!stream || !Number.isSafeInteger(maxBytes) || maxBytes < 0 || maxBytes > MAX_INBOX_BODY_BYTES) {
    return { ok: false, status: 400, error: "Invalid request body." };
  }

  // One fixed-size buffer bounds memory independently of how many chunks the stream emits.
  const bytes = new Uint8Array(maxBytes);
  let reader: ReadableStreamDefaultReader<Uint8Array>;
  try {
    // A caller may pass a stream that is already locked; fail closed instead of throwing.
    reader = stream.getReader();
  } catch {
    return { ok: false, status: 400, error: "Invalid request body." };
  }

  let totalBytes = 0;
  let totalChunks = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      totalChunks++;
      if (totalChunks > MAX_INBOX_BODY_CHUNKS) {
        try { await reader.cancel(); } catch { /* best-effort cancellation */ }
        return { ok: false, status: 400, error: "Invalid request body." };
      }
      if (!(value instanceof Uint8Array)) {
        try { await reader.cancel(); } catch { /* best-effort cancellation */ }
        return { ok: false, status: 400, error: "Invalid request body." };
      }
      // Read the intrinsic typed-array slot, not an overridable instance property.
      const chunkByteLength = TYPED_ARRAY_BYTE_LENGTH_GETTER?.call(value);
      if (typeof chunkByteLength !== "number") {
        try { await reader.cancel(); } catch { /* best-effort cancellation */ }
        return { ok: false, status: 400, error: "Invalid request body." };
      }
      if (totalBytes + chunkByteLength > maxBytes) {
        // A failed underlying cancellation must not turn an oversized request into an uncaught error.
        try { await reader.cancel(); } catch { /* best-effort cancellation */ }
        return { ok: false, status: 413, error: "Request is too large." };
      }
      bytes.set(value, totalBytes);
      totalBytes += chunkByteLength;
    }
  } catch {
    // Treat transport/stream failures as malformed input; do not expose stream internals.
    try { await reader.cancel(); } catch { /* best-effort cancellation */ }
    return { ok: false, status: 400, error: "Invalid request body." };
  } finally {
    reader.releaseLock();
  }

  try {
    const parsed: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes.subarray(0, totalBytes)));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return { ok: false, status: 400, error: "Invalid request body." };
    return { ok: true, body: parsed as Record<string, unknown> };
  } catch { return { ok: false, status: 400, error: "Invalid request body." }; }
}
