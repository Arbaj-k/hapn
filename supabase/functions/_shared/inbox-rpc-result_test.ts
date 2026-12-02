import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { isInboxSubmissionId } from "./inbox-rpc-result.ts";

Deno.test("accepts canonical UUID scalar returned by inbox RPC", () => {
  assertEquals(isInboxSubmissionId("550e8400-e29b-41d4-a716-446655440000"), true);
  assertEquals(isInboxSubmissionId("550E8400-E29B-41D4-A716-446655440000"), true);
});

Deno.test("rejects malformed or unexpected inbox RPC result values", () => {
  for (const value of [
    null, undefined, "", "not-a-uuid", "550e8400-e29b-41d4-a716",
    [], {}, 123, ["550e8400-e29b-41d4-a716-446655440000"],
  ]) {
    assertEquals(isInboxSubmissionId(value), false);
  }
});
