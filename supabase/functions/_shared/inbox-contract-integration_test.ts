import { assertEquals, assert } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { parseInboxPayload } from "./inbox-payload.ts";
import { resolveInboxUserId } from "./inbox-auth.ts";
import { runInboxSecurityPipeline } from "./inbox-security-pipeline.ts";
import { classifyInboxRpcFailure } from "./inbox-rpc-error.ts";

const validInput = {
  p_idempotency_key: "123e4567-e89b-12d3-a456-426614174000",
  p_first_name: "  Campus ",
  p_last_name: " Student ",
  p_email: "STUDENT@EXAMPLE.TEST",
  p_message: "Please contact me about this event.",
  p_source_type: "message",
};

Deno.test("end-to-end guest submission passes normalized allowlisted payload to privileged RPC", async () => {
  const parsed = parseInboxPayload(validInput);
  assert(parsed.ok);
  assertEquals(parsed.payload.p_email, "student@example.test");
  assertEquals(parsed.payload.p_first_name, "Campus");
  let calls: string[] = [];
  const result = await runInboxSecurityPipeline(
    async () => { calls.push("turnstile"); return "valid"; },
    async () => {
      calls.push("auth");
      return await resolveInboxUserId("", "anon-key", async () => {
        throw new Error("guest must not resolve a user");
      });
    },
    async (userId) => {
      calls.push("rpc");
      assertEquals(userId, null);
      assertEquals(Object.keys(parsed.payload).sort(), [
        "p_college_id","p_email","p_first_name","p_idempotency_key","p_last_name","p_message",
        "p_phone","p_source_id","p_source_label","p_source_type",
      ]);
      return { data: "inbox-row-id", error: null };
    },
  );
  assertEquals(calls, ["turnstile","auth","rpc"]);
  assertEquals(result, { kind: "submitted", data: "inbox-row-id", error: null });
});

Deno.test("Turnstile rejection stops authentication and privileged RPC", async () => {
  let authCalls = 0, rpcCalls = 0;
  const result = await runInboxSecurityPipeline(
    async () => "rejected",
    async () => { authCalls++; return { ok: true, userId: null }; },
    async () => { rpcCalls++; return { data: null, error: null }; },
  );
  assertEquals(result, { kind: "turnstile-rejected" });
  assertEquals(authCalls, 0);
  assertEquals(rpcCalls, 0);
});

Deno.test("invalid bearer stops privileged RPC after successful Turnstile", async () => {
  let rpcCalls = 0;
  const auth = await resolveInboxUserId("Bearer expired-token", "anon-key", async () => ({
    user: null, error: new Error("invalid JWT"),
  }));
  assertEquals(auth, { ok: false });
  const result = await runInboxSecurityPipeline(
    async () => "valid",
    async () => auth,
    async () => { rpcCalls++; return { data: null, error: null }; },
  );
  assertEquals(result, { kind: "auth-rejected" });
  assertEquals(rpcCalls, 0);
});

Deno.test("authenticated submission forwards only verified Auth user id", async () => {
  const parsed = parseInboxPayload(validInput);
  assert(parsed.ok);
  const auth = await resolveInboxUserId("Bearer valid-token", "anon-key", async (token) => ({
    user: token === "valid-token" ? { id: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa" } : null,
    error: null,
  }));
  assert(auth.ok);
  let forwarded: string | null = null;
  const result = await runInboxSecurityPipeline(
    async () => "valid",
    async () => auth,
    async (userId) => { forwarded = userId; return { data: "row", error: null }; },
  );
  assertEquals(forwarded, "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa");
  assertEquals(result.kind, "submitted");
});

Deno.test("unexpected database errors never expose schema or permission details", () => {
  const result = classifyInboxRpcFailure({ message: "permission denied for table hapn_inbox; column secret_token" });
  assertEquals(result.status, 500);
  assertEquals(result.message, "The request could not be completed. Please try again later.");
});

Deno.test("database rate limit remains an explicit HTTP 429 contract", () => {
  const result = classifyInboxRpcFailure({ message: "Too many messages from this account. Please try again later." });
  assertEquals(result.status, 429);
});
