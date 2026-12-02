import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { runInboxSecurityPipeline } from "./inbox-security-pipeline.ts";

Deno.test("rejected Turnstile stops before auth and privileged RPC", async () => {
  const calls: string[] = [];
  const result = await runInboxSecurityPipeline(
    async () => { calls.push("turnstile"); return "rejected"; },
    async () => { calls.push("auth"); return { ok: true, userId: null }; },
    async () => { calls.push("rpc"); return { data: "id", error: null }; },
  );
  assertEquals(result, { kind: "turnstile-rejected" });
  assertEquals(calls, ["turnstile"]);
});

Deno.test("unavailable Turnstile stops before auth and privileged RPC", async () => {
  const calls: string[] = [];
  const result = await runInboxSecurityPipeline(
    async () => { calls.push("turnstile"); return "unavailable"; },
    async () => { calls.push("auth"); return { ok: true, userId: null }; },
    async () => { calls.push("rpc"); return { data: "id", error: null }; },
  );
  assertEquals(result, { kind: "turnstile-unavailable" });
  assertEquals(calls, ["turnstile"]);
});

Deno.test("invalid bearer identity stops before privileged RPC", async () => {
  const calls: string[] = [];
  const result = await runInboxSecurityPipeline(
    async () => { calls.push("turnstile"); return "valid"; },
    async () => { calls.push("auth"); return { ok: false }; },
    async () => { calls.push("rpc"); return { data: "id", error: null }; },
  );
  assertEquals(result, { kind: "auth-rejected" });
  assertEquals(calls, ["turnstile", "auth"]);
});

Deno.test("guest request reaches privileged RPC only after successful Turnstile", async () => {
  const calls: string[] = [];
  const result = await runInboxSecurityPipeline(
    async () => { calls.push("turnstile"); return "valid"; },
    async () => { calls.push("auth"); return { ok: true, userId: null }; },
    async (userId) => { calls.push("rpc:" + userId); return { data: "inbox-1", error: null }; },
  );
  assertEquals(result, { kind: "submitted", data: "inbox-1", error: null });
  assertEquals(calls, ["turnstile", "auth", "rpc:null"]);
});

Deno.test("verified user id is passed to privileged RPC only after both gates", async () => {
  const calls: string[] = [];
  const result = await runInboxSecurityPipeline(
    async () => { calls.push("turnstile"); return "valid"; },
    async () => { calls.push("auth"); return { ok: true, userId: "verified-user" }; },
    async (userId) => { calls.push("rpc:" + userId); return { data: "inbox-2", error: null }; },
  );
  assertEquals(result.kind, "submitted");
  assertEquals(calls, ["turnstile", "auth", "rpc:verified-user"]);
});


Deno.test("Turnstile verifier exception propagates without attempting auth or privileged RPC", async () => {
  const calls: string[] = [];
  let caught = false;
  try {
    await runInboxSecurityPipeline(
      async () => { calls.push("turnstile"); throw new Error("private verifier failure"); },
      async () => { calls.push("auth"); return { ok: true, userId: null }; },
      async () => { calls.push("rpc"); return { data: "id", error: null }; },
    );
  } catch (error) {
    caught = error instanceof Error && error.message === "private verifier failure";
  }
  assertEquals(caught, true);
  assertEquals(calls, ["turnstile"]);
});

Deno.test("auth resolver exception propagates without attempting privileged RPC", async () => {
  const calls: string[] = [];
  let caught = false;
  try {
    await runInboxSecurityPipeline(
      async () => { calls.push("turnstile"); return "valid"; },
      async () => { calls.push("auth"); throw new Error("private auth failure"); },
      async () => { calls.push("rpc"); return { data: "id", error: null }; },
    );
  } catch (error) {
    caught = error instanceof Error && error.message === "private auth failure";
  }
  assertEquals(caught, true);
  assertEquals(calls, ["turnstile", "auth"]);
});


Deno.test("unexpected Turnstile verifier results fail closed before auth and privileged RPC", async () => {
  for (const unexpected of [undefined, null, "maybe", { success: true }]) {
    const calls: string[] = [];
    const result = await runInboxSecurityPipeline(
      async () => unexpected as "valid" | "rejected" | "unavailable",
      async () => { calls.push("auth"); return { ok: true, userId: null }; },
      async () => { calls.push("rpc"); return { data: "id", error: null }; },
    );
    assertEquals(result, { kind: "turnstile-rejected" });
    assertEquals(calls, []);
  }
});


Deno.test("malformed successful auth results fail closed before privileged RPC", async () => {
  const invalidIdentities = [undefined, "", "   ", " user-id ", 42, {}];
  for (const userId of invalidIdentities) {
    const calls: string[] = [];
    const result = await runInboxSecurityPipeline(
      async () => "valid",
      async () => ({ ok: true, userId } as unknown as { ok: true; userId: string | null }),
      async () => { calls.push("rpc"); return { data: "id", error: null }; },
    );
    assertEquals(result, { kind: "auth-rejected" });
    assertEquals(calls, []);
  }
});

Deno.test("explicit guest identity remains valid after auth result validation", async () => {
  const calls: string[] = [];
  const result = await runInboxSecurityPipeline(
    async () => "valid",
    async () => ({ ok: true, userId: null }),
    async (userId) => { calls.push(String(userId)); return { data: "guest-row", error: null }; },
  );
  assertEquals(result, { kind: "submitted", data: "guest-row", error: null });
  assertEquals(calls, ["null"]);
});

Deno.test("privileged RPC exception returns unavailable and never reports submission success", async () => {
  const calls: string[] = [];
  const result = await runInboxSecurityPipeline(
    async () => { calls.push("turnstile"); return "valid"; },
    async () => { calls.push("auth"); return { ok: true, userId: null }; },
    async () => { calls.push("rpc"); throw new Error("network timeout"); },
  );
  assertEquals(result, { kind: "rpc-unavailable" });
  assertEquals(calls, ["turnstile", "auth", "rpc"]);
});
