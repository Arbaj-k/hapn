import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { parseInboxPayload } from "./inbox-payload.ts";

const valid = {
  p_idempotency_key: "123e4567-e89b-12d3-a456-426614174000",
  p_first_name: " Ada ", p_last_name: " Lovelace ", p_email: "ADA@example.com",
  p_message: " Please contact me ", p_phone: "", p_college_id: null,
};

Deno.test("projects and normalizes only the supported RPC fields", () => {
  assertEquals(parseInboxPayload(valid), {
    ok: true,
    payload: {
      p_idempotency_key: "123e4567-e89b-12d3-a456-426614174000", p_college_id: null, p_first_name: "Ada", p_last_name: "Lovelace",
      p_email: "ada@example.com", p_phone: null, p_message: "Please contact me",
      p_source_type: "message", p_source_id: null, p_source_label: null,
    },
  });
});
Deno.test("rejects unknown keys instead of forwarding client-controlled fields", () => {
  assertEquals(parseInboxPayload({ ...valid, p_user_id: "attacker" }).ok, false);
});
Deno.test("rejects non-string required and optional values", () => {
  assertEquals(parseInboxPayload({ ...valid, p_first_name: 123 }).ok, false);
  assertEquals(parseInboxPayload({ ...valid, p_phone: 123 }).ok, false);
});
Deno.test("enforces first name, last name, email and message bounds", () => {
  assertEquals(parseInboxPayload({ ...valid, p_first_name: "x".repeat(61) }).ok, false);
  assertEquals(parseInboxPayload({ ...valid, p_last_name: "x".repeat(61) }).ok, false);
  assertEquals(parseInboxPayload({ ...valid, p_email: "x".repeat(255) }).ok, false);
  assertEquals(parseInboxPayload({ ...valid, p_message: "tiny" }).ok, false);
  assertEquals(parseInboxPayload({ ...valid, p_message: "x".repeat(5001) }).ok, false);
});
Deno.test("requires a valid idempotency UUID", () => {
  assertEquals(parseInboxPayload({ ...valid, p_idempotency_key: "bad" }).ok, false);
  assertEquals(parseInboxPayload({ ...valid, p_idempotency_key: null }).ok, false);
});
Deno.test("validates UUID fields and source type allowlist", () => {
  assertEquals(parseInboxPayload({ ...valid, p_college_id: "not-a-uuid" }).ok, false);
  assertEquals(parseInboxPayload({ ...valid, p_source_id: "not-a-uuid" }).ok, false);
  assertEquals(parseInboxPayload({ ...valid, p_source_type: "admin_override" }).ok, false);
});
Deno.test("allows supported report source types and valid UUID references", () => {
  const input = { ...valid, p_source_type: "event_report",
    p_source_id: "123e4567-e89b-12d3-a456-426614174000",
    p_college_id: "123e4567-e89b-12d3-a456-426614174000" };
  assertEquals(parseInboxPayload(input).ok, true);
});
