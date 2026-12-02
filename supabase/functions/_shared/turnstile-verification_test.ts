import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { isValidHapnTurnstileVerification } from "./turnstile-verification.ts";

Deno.test("accepts valid Hapn token for apex hostname", () => {
  assertEquals(isValidHapnTurnstileVerification({
    success: true, hostname: "hapn.info", action: "hapn_contact",
  }), true);
});

Deno.test("accepts valid Hapn token for www hostname", () => {
  assertEquals(isValidHapnTurnstileVerification({
    success: true, hostname: "www.hapn.info", action: "hapn_contact",
  }), true);
});

Deno.test("rejects failed, expired, or replayed verification", () => {
  assertEquals(isValidHapnTurnstileVerification({
    success: false, hostname: "hapn.info", action: "hapn_contact",
  }), false);
});

Deno.test("rejects unexpected hostname", () => {
  assertEquals(isValidHapnTurnstileVerification({
    success: true, hostname: "evil.example", action: "hapn_contact",
  }), false);
});

Deno.test("rejects unexpected action", () => {
  assertEquals(isValidHapnTurnstileVerification({
    success: true, hostname: "hapn.info", action: "login",
  }), false);
});

Deno.test("rejects missing, null, array, and primitive responses", () => {
  for (const value of [null, undefined, [], "ok", 42, {}]) {
    assertEquals(isValidHapnTurnstileVerification(value), false);
  }
});
