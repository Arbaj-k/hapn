export type InboxBodyResult =
  | { ok: true; body: Record<string, unknown> }
  | { ok: false; status: 400 | 413; error: "Invalid request body." | "Request is too large." };

export async function readInboxJsonBody(stream: ReadableStream<Uint8Array> | null, maxBytes = 16000): Promise<InboxBodyResult> {
  if (!stream) return { ok: false, status: 400, error: "Invalid request body." };
  const reader = stream.getReader();
  const chunks: Uint8Array[] = [];
  let totalBytes = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      totalBytes += value.byteLength;
      if (totalBytes > maxBytes) {
        // A failed underlying cancellation must not turn an oversized request into an uncaught error.
        try { await reader.cancel(); } catch { /* best-effort cancellation */ }
        return { ok: false, status: 413, error: "Request is too large." };
      }
      chunks.push(value);
    }
  } catch {
    // Treat transport/stream failures as malformed input; do not expose stream internals.
    try { await reader.cancel(); } catch { /* best-effort cancellation */ }
    return { ok: false, status: 400, error: "Invalid request body." };
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(totalBytes);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  try {
    const parsed: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return { ok: false, status: 400, error: "Invalid request body." };
    return { ok: true, body: parsed as Record<string, unknown> };
  } catch { return { ok: false, status: 400, error: "Invalid request body." }; }
}
