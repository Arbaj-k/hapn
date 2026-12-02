import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { classifyTurnstileResponse } from "./turnstile-siteverify-response.ts";

Deno.test("accepts a valid Siteverify HTTP response", async () => {
  const response = new Response(JSON.stringify({
    success: true, hostname: "hapn.info", action: "hapn_contact",
  }), { status: 200 });
  assertEquals(await classifyTurnstileResponse(response), { kind: "valid" });
});

Deno.test("treats provider HTTP errors as unavailable, not token rejection", async () => {
  assertEquals(await classifyTurnstileResponse(new Response("down", { status: 503 })), { kind: "unavailable" });
});

Deno.test("treats malformed provider JSON as unavailable", async () => {
  assertEquals(await classifyTurnstileResponse(new Response("{broken", { status: 200 })), { kind: "unavailable" });
});

Deno.test("treats a valid JSON negative verification as rejected", async () => {
  const response = new Response(JSON.stringify({
    success: false, hostname: "hapn.info", action: "hapn_contact",
  }), { status: 200 });
  assertEquals(await classifyTurnstileResponse(response), { kind: "rejected" });
});

Deno.test("treats wrong hostname and wrong action as rejected", async () => {
  for (const payload of [
    { success: true, hostname: "attacker.example", action: "hapn_contact" },
    { success: true, hostname: "hapn.info", action: "login" },
  ]) {
    assertEquals(
      await classifyTurnstileResponse(new Response(JSON.stringify(payload), { status: 200 })),
      { kind: "rejected" },
    );
  }
});


Deno.test("treats Siteverify response stream read failures as unavailable", async () => {
  const response = new Response(
    new ReadableStream({
      start(controller) {
        controller.error(new Error("private provider stream failure"));
      },
    }),
    { status: 200 },
  );
  assertEquals(await classifyTurnstileResponse(response), { kind: "unavailable" });
});

Deno.test("treats an empty successful Siteverify response body as unavailable", async () => {
  assertEquals(
    await classifyTurnstileResponse(new Response(null, { status: 200 })),
    { kind: "unavailable" },
  );
});
