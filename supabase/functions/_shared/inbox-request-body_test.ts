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


Deno.test("accepts a valid JSON object split across multiple stream chunks", async () => {
  const bytes = new TextEncoder().encode('{"turnstile_token":"split-token"}');
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(bytes.slice(0, 9));
      controller.enqueue(bytes.slice(9, 19));
      controller.enqueue(bytes.slice(19));
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: true,
    body: { turnstile_token: "split-token" },
  });
});

Deno.test("accepts a body whose byte length is exactly the configured limit", async () => {
  const prefix = '{"ok":true}';
  const exact = prefix + " ".repeat(16000 - new TextEncoder().encode(prefix).byteLength);
  assertEquals(new TextEncoder().encode(exact).byteLength, 16000);
  assertEquals(await readInboxJsonBody(streamOf(new TextEncoder().encode(exact)), 16000), {
    ok: true,
    body: { ok: true },
  });
});

Deno.test("cancels the stream as soon as a chunk crosses the byte limit", async () => {
  let cancelled = false;
  const stream = new ReadableStream<Uint8Array>({
    pull(controller) {
      controller.enqueue(new Uint8Array(16001));
    },
    cancel() {
      cancelled = true;
    },
  });
  assertEquals(await readInboxJsonBody(stream, 16000), {
    ok: false,
    status: 413,
    error: "Request is too large.",
  });
  assertEquals(cancelled, true);
});


Deno.test("counts UTF-8 bytes rather than JavaScript characters for the size limit", async () => {
  const json = '{"value":"é"}';
  const encoded = new TextEncoder().encode(json);
  assertEquals(encoded.byteLength, json.length + 1);
  assertEquals(await readInboxJsonBody(streamOf(encoded), json.length), {
    ok: false,
    status: 413,
    error: "Request is too large.",
  });
});

Deno.test("ignores empty chunks while reading a valid streamed JSON body", async () => {
  const bytes = new TextEncoder().encode('{"ok":true}');
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(new Uint8Array());
      controller.enqueue(bytes.slice(0, 4));
      controller.enqueue(new Uint8Array());
      controller.enqueue(bytes.slice(4));
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: true,
    body: { ok: true },
  });
});

Deno.test("rejects an empty stream as an invalid JSON body", async () => {
  assertEquals(await readInboxJsonBody(streamOf(new Uint8Array())), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
});


Deno.test("maps a failed request body stream to a safe invalid-body result", async () => {
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.error(new Error("private transport failure detail"));
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
});

Deno.test("keeps the oversized-body response when underlying stream cancellation fails", async () => {
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(new Uint8Array(16001));
    },
    cancel() {
      throw new Error("private cancellation failure detail");
    },
  });
  assertEquals(await readInboxJsonBody(stream, 16000), {
    ok: false,
    status: 413,
    error: "Request is too large.",
  });
});


Deno.test("handles many empty and tiny chunks without changing the parsed result", async () => {
  const bytes = new TextEncoder().encode('{"ok":true}');
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (let i = 0; i < 5000; i++) controller.enqueue(new Uint8Array());
      for (const byte of bytes) controller.enqueue(new Uint8Array([byte]));
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: true,
    body: { ok: true },
  });
});

Deno.test("rejects invalid or above-ceiling body buffer limits safely", async () => {
  const body = streamOf(new TextEncoder().encode('{"ok":true}'));
  assertEquals(await readInboxJsonBody(body, -1), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
  assertEquals(await readInboxJsonBody(streamOf(new TextEncoder().encode('{"ok":true}')), 16001), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
});


Deno.test("rejects a partial JSON body when the stream fails after delivering bytes", async () => {
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(new TextEncoder().encode('{"ok":true}'));
      controller.error(new Error("private mid-stream transport failure"));
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
});


Deno.test("rejects an already locked request body stream without throwing", async () => {
  const stream = streamOf(new TextEncoder().encode('{"ok":true}'));
  const heldReader = stream.getReader();
  try {
    assertEquals(await readInboxJsonBody(stream), {
      ok: false,
      status: 400,
      error: "Invalid request body.",
    });
  } finally {
    heldReader.releaseLock();
  }
});


Deno.test("rejects a non-byte request stream chunk without throwing", async () => {
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue({ unexpected: "object" } as unknown as Uint8Array);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
});


Deno.test("handles a zero-byte body limit without allocating or accepting bytes", async () => {
  assertEquals(await readInboxJsonBody(streamOf(new Uint8Array()), 0), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
  assertEquals(await readInboxJsonBody(streamOf(new TextEncoder().encode("{}")), 0), {
    ok: false,
    status: 413,
    error: "Request is too large.",
  });
});


Deno.test("preserves the oversized response when underlying stream cancellation fails", async () => {
  let cancelCalled = false;
  const stream = new ReadableStream<Uint8Array>({
    pull(controller) {
      controller.enqueue(new TextEncoder().encode("12345"));
    },
    cancel() {
      cancelCalled = true;
      throw new Error("private cancellation failure");
    },
  });
  assertEquals(await readInboxJsonBody(stream, 4), {
    ok: false,
    status: 413,
    error: "Request is too large.",
  });
  assertEquals(cancelCalled, true);
});


Deno.test("releases request stream reader locks after success and failure paths", async () => {
  const validStream = streamOf(new TextEncoder().encode('{"ok":true}'));
  assertEquals((await readInboxJsonBody(validStream)).ok, true);
  assertEquals(validStream.locked, false);

  const invalidJsonStream = streamOf(new TextEncoder().encode("{"));
  assertEquals((await readInboxJsonBody(invalidJsonStream)).ok, false);
  assertEquals(invalidJsonStream.locked, false);

  const oversizedStream = new ReadableStream<Uint8Array>({
    pull(controller) {
      controller.enqueue(new TextEncoder().encode("12345"));
    },
    cancel() {
      throw new Error("private cancellation failure");
    },
  });
  assertEquals(await readInboxJsonBody(oversizedStream, 4), {
    ok: false,
    status: 413,
    error: "Request is too large.",
  });
  assertEquals(oversizedStream.locked, false);

  const erroredStream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.error(new Error("private stream failure"));
    },
  });
  assertEquals(await readInboxJsonBody(erroredStream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
  assertEquals(erroredStream.locked, false);
});


Deno.test("rejects malformed UTF-8 request bodies without exposing decoder errors", async () => {
  const malformedUtf8 = new Uint8Array([0x7b, 0x22, 0x78, 0x22, 0x3a, 0xc3, 0x28, 0x7d]);
  assertEquals(await readInboxJsonBody(streamOf(malformedUtf8)), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
});


Deno.test("rejects non-integer and unsafe body buffer limits without acquiring the stream", async () => {
  const invalidLimits = [NaN, Infinity, -Infinity, 1.5, Number.MAX_SAFE_INTEGER + 1];
  for (const limit of invalidLimits) {
    const stream = streamOf(new TextEncoder().encode('{"ok":true}'));
    assertEquals(await readInboxJsonBody(stream, limit), {
      ok: false,
      status: 400,
      error: "Invalid request body.",
    });
    assertEquals(stream.locked, false);
  }
});


Deno.test("rejects null and primitive request stream chunks without throwing", async () => {
  const malformedChunks: unknown[] = [null, undefined, 0, 17, "not bytes", true];
  for (const chunk of malformedChunks) {
    const stream = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(chunk as Uint8Array);
        controller.close();
      },
    });
    assertEquals(await readInboxJsonBody(stream), {
      ok: false,
      status: 400,
      error: "Invalid request body.",
    });
    assertEquals(stream.locked, false);
  }
});


Deno.test("ignores empty chunks between valid inbox JSON byte chunks", async () => {
  const encoded = new TextEncoder().encode('{"message":"hello"}');
  const chunks = [new Uint8Array(), encoded.slice(0, 5), new Uint8Array(), encoded.slice(5), new Uint8Array()];
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (const chunk of chunks) controller.enqueue(chunk);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: true,
    body: { message: "hello" },
  });
  assertEquals(stream.locked, false);
});

Deno.test("decodes UTF-8 code points split across inbox stream chunks", async () => {
  const encoded = new TextEncoder().encode('{"message":"café"}');
  const splitAt = encoded.indexOf(0xc3) + 1;
  const chunks = [encoded.slice(0, splitAt), new Uint8Array(), encoded.slice(splitAt)];
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (const chunk of chunks) controller.enqueue(chunk);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: true,
    body: { message: "café" },
  });
  assertEquals(stream.locked, false);
});


Deno.test("accepts an exact-limit JSON body split across many chunks and empty chunks", async () => {
  const prefix = '{"ok":true}';
  const encodedPrefix = new TextEncoder().encode(prefix);
  const exact = new Uint8Array(64);
  exact.fill(0x20);
  exact.set(encodedPrefix);
  const chunks: Uint8Array[] = [new Uint8Array()];
  for (let offset = 0; offset < exact.byteLength; offset += 7) {
    chunks.push(exact.slice(offset, Math.min(offset + 7, exact.byteLength)));
    chunks.push(new Uint8Array());
  }
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (const chunk of chunks) controller.enqueue(chunk);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream, exact.byteLength), {
    ok: true,
    body: { ok: true },
  });
  assertEquals(stream.locked, false);
});

Deno.test("rejects a fragmented body one byte over the configured limit", async () => {
  const bytes = new TextEncoder().encode('{"ok":true} ');
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (const byte of bytes) controller.enqueue(new Uint8Array([byte]));
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream, bytes.byteLength - 1), {
    ok: false,
    status: 413,
    error: "Request is too large.",
  });
  assertEquals(stream.locked, false);
});


Deno.test("rejects array-like objects that spoof Uint8Array request chunks", async () => {
  const spoofedChunk = { byteLength: 2, length: 2, 0: 0x7b, 1: 0x7d };
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(spoofedChunk as unknown as Uint8Array);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
  assertEquals(stream.locked, false);
});

Deno.test("rejects request chunks with throwing byteLength getters safely", async () => {
  const hostileChunk = Object.defineProperty({}, "byteLength", {
    get() { throw new Error("private chunk getter failure"); },
  });
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(hostileChunk as unknown as Uint8Array);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
  assertEquals(stream.locked, false);
});


Deno.test("rejects proxied byte chunks whose prototype inspection throws", async () => {
  const hostileChunk = new Proxy(new Uint8Array([0x7b, 0x7d]), {
    getPrototypeOf() { throw new Error("private prototype trap failure"); },
  });
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(hostileChunk as unknown as Uint8Array);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
  assertEquals(stream.locked, false);
});

Deno.test("rejects detached Uint8Array request chunks safely", async () => {
  const buffer = new ArrayBuffer(2);
  const detachedView = new Uint8Array(buffer);
  structuredClone(buffer, { transfer: [buffer] });
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(detachedView);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
  assertEquals(stream.locked, false);
});


Deno.test("uses intrinsic byte length when a Uint8Array instance shadows byteLength", async () => {
  const firstChunk = new Uint8Array(new TextEncoder().encode('{"ok":'));
  Object.defineProperty(firstChunk, "byteLength", { value: 1 });
  const secondChunk = new TextEncoder().encode("true}");
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(firstChunk);
      controller.enqueue(secondChunk);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: true,
    body: { ok: true },
  });
  assertEquals(stream.locked, false);
});


Deno.test("rejects streams exceeding the request chunk-count ceiling", async () => {
  let cancelCalled = false;
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (let i = 0; i < 32769; i++) controller.enqueue(new Uint8Array());
    },
    cancel() {
      cancelCalled = true;
    },
  });
  assertEquals(await readInboxJsonBody(stream), {
    ok: false,
    status: 400,
    error: "Invalid request body.",
  });
  assertEquals(cancelCalled, true);
  assertEquals(stream.locked, false);
});


Deno.test("does not let a shadowed byteLength bypass the inbox body size limit", async () => {
  const oversizedChunk = new Uint8Array(new TextEncoder().encode("{\"ok\":true}"));
  Object.defineProperty(oversizedChunk, "byteLength", { value: 1 });
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(oversizedChunk);
      controller.close();
    },
  });
  assertEquals(await readInboxJsonBody(stream, 4), {
    ok: false,
    status: 413,
    error: "Request is too large.",
  });
  assertEquals(stream.locked, false);
});
