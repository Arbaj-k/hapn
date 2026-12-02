import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { resolveInboxUserId } from "./inbox-auth.ts";

Deno.test("missing Authorization remains a guest request without auth lookup", async () => {
  let calls = 0;
  const result = await resolveInboxUserId("", "anon-key", async () => {
    calls++;
    return { user: null, error: null };
  });
  assertEquals(result, { ok: true, userId: null });
  assertEquals(calls, 0);
});

Deno.test("anon API key remains a guest request without auth lookup", async () => {
  let calls = 0;
  const result = await resolveInboxUserId("Bearer anon-key", "anon-key", async () => {
    calls++;
    return { user: null, error: null };
  });
  assertEquals(result, { ok: true, userId: null });
  assertEquals(calls, 0);
});

Deno.test("valid bearer token resolves only the verified user id", async () => {
  let received = "";
  const result = await resolveInboxUserId("Bearer user-token", "anon-key", async (token) => {
    received = token;
    return { user: { id: "user-123" }, error: null };
  });
  assertEquals(received, "user-token");
  assertEquals(result, { ok: true, userId: "user-123" });
});

Deno.test("invalid bearer token is rejected", async () => {
  const result = await resolveInboxUserId("Bearer expired-token", "anon-key", async () => ({
    user: null, error: new Error("invalid token"),
  }));
  assertEquals(result, { ok: false });
});

Deno.test("missing user despite no reported error is rejected", async () => {
  const result = await resolveInboxUserId("Bearer empty-user-token", "anon-key", async () => ({
    user: null, error: null,
  }));
  assertEquals(result, { ok: false });
});

Deno.test("whitespace-only Authorization is rejected instead of downgraded to guest", async () => {
  let calls = 0;
  const result = await resolveInboxUserId("   ", "anon-key", async () => {
    calls++;
    return { user: null, error: null };
  });
  assertEquals(result, { ok: false });
  assertEquals(calls, 0);
});

Deno.test("Bearer scheme without a token is rejected instead of downgraded to guest", async () => {
  let calls = 0;
  const result = await resolveInboxUserId("Bearer   ", "anon-key", async () => {
    calls++;
    return { user: null, error: null };
  });
  assertEquals(result, { ok: false });
  assertEquals(calls, 0);
});

Deno.test("unsupported authorization schemes are rejected without auth lookup", async () => {
  let calls = 0;
  const result = await resolveInboxUserId("Basic credentials", "anon-key", async () => {
    calls++;
    return { user: null, error: null };
  });
  assertEquals(result, { ok: false });
  assertEquals(calls, 0);
});

Deno.test("Bearer header with extra credential fields is rejected", async () => {
  let calls = 0;
  const result = await resolveInboxUserId("Bearer token extra", "anon-key", async () => {
    calls++;
    return { user: { id: "user-123" }, error: null };
  });
  assertEquals(result, { ok: false });
  assertEquals(calls, 0);
});

Deno.test("thrown auth lookup/network failures are rejected without guest downgrade", async () => {
  const result = await resolveInboxUserId("Bearer user-token", "anon-key", async () => {
    throw new Error("network unavailable");
  });
  assertEquals(result, { ok: false });
});
