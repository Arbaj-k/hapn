import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { classifyInboxRpcFailure } from "./inbox-rpc-error.ts";

Deno.test("maps email and account throttles to HTTP 429", () => {
  assertEquals(classifyInboxRpcFailure({ message: "Too many messages from this email. Please try again later." }), {
    status: 429, message: "Too many messages from this email. Please try again later.",
  });
  assertEquals(classifyInboxRpcFailure({ message: "Too many messages from this account. Please try again later." }), {
    status: 429, message: "Too many messages from this account. Please try again later.",
  });
});
Deno.test("allows only explicitly approved validation messages", () => {
  assertEquals(classifyInboxRpcFailure({ message: "Enter a valid email address." }), {
    status: 400, message: "Enter a valid email address.",
  });
  assertEquals(classifyInboxRpcFailure({ message: "Post college does not match." }), {
    status: 400, message: "Post college does not match.",
  });
});
Deno.test("hides SQL, schema, and unexpected provider details", () => {
  const generic = { status: 500, message: "The request could not be completed. Please try again later." };
  assertEquals(classifyInboxRpcFailure({ message: "relation public.hapn_inbox does not exist" }), generic);
  assertEquals(classifyInboxRpcFailure({ message: "permission denied for table hapn_inbox" }), generic);
  assertEquals(classifyInboxRpcFailure(new Error("secret detail")), generic);
  assertEquals(classifyInboxRpcFailure(null), generic);
  assertEquals(classifyInboxRpcFailure({}), generic);
});

Deno.test("unknown, malformed, and provider failures map to generic HTTP 500", () => {
  const expected = { status: 500, message: "The request could not be completed. Please try again later." };
  for (const error of [null, undefined, {}, new Error("connection reset"), { message: "permission denied for table hapn_inbox" }, { message: "relation does not exist" }]) {
    assertEquals(classifyInboxRpcFailure(error), expected);
  }
});

Deno.test("maps idempotency key payload conflicts to HTTP 409", () => {
  assertEquals(classifyInboxRpcFailure({ message: "This submission key was already used for different details." }), {
    status: 409, message: "This submission key was already used for different details.",
  });
});
