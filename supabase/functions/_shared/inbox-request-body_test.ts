import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { readInboxJsonBody } from "./inbox-request-body.ts";
function streamOf(bytes: Uint8Array): ReadableStream<Uint8Array> {
  return new ReadableStream({ start(controller) { controller.enqueue(bytes); controller.close(); } });
}
Deno.test("rejects absent request body", async () => {
  assertEquals(await readInboxJsonBody(null), { ok: false, status: 400, error: "Invalid request body." });
});
Deno.test("accepts a valid JSON object", async () => {
  assertEquals(await readInboxJsonBody(streamOf(new TextEncoder().encode('{"turnstile_token":"abc"}'))), { ok: true, body: { turnstile_token: "abc" } });
});
Deno.test("rejects malformed JSON", async () => {
  assertEquals(await readInboxJsonBody(streamOf(new TextEncoder().encode("{broken"))), { ok: false, status: 400, error: "Invalid request body." });
});
Deno.test("rejects invalid UTF-8", async () => {
  assertEquals(await readInboxJsonBody(streamOf(new Uint8Array([0x7b, 0xff, 0x7d]))), { ok: false, status: 400, error: "Invalid request body." });
});
Deno.test("rejects JSON primitives, arrays and null", async () => {
  for (const value of ["null", "[]", '"text"', "42", "true"]) assertEquals(await readInboxJsonBody(streamOf(new TextEncoder().encode(value))), { ok: false, status: 400, error: "Invalid request body." });
});
Deno.test("rejects oversized chunked body without Content-Length", async () => {
  const stream = new ReadableStream<Uint8Array>({ start(controller) { controller.enqueue(new Uint8Array(9000)); controller.enqueue(new Uint8Array(7001)); }, cancel() {} });
  assertEquals(await readInboxJsonBody(stream, 16000), { ok: false, status: 413, error: "Request is too large." });
});
