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
  const generic = { status: 400, message: "Could not submit your message. Please check your details and try again." };
  assertEquals(classifyInboxRpcFailure({ message: "relation public.hapn_inbox does not exist" }), generic);
  assertEquals(classifyInboxRpcFailure({ message: "permission denied for table hapn_inbox" }), generic);
  assertEquals(classifyInboxRpcFailure(new Error("secret detail")), generic);
  assertEquals(classifyInboxRpcFailure(null), generic);
  assertEquals(classifyInboxRpcFailure({}), generic);
});
