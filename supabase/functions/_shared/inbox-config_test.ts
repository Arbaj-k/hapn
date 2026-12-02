import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { hasRequiredInboxConfiguration } from "./inbox-config.ts";

const valid = {
  SUPABASE_URL: "https://project.supabase.co",
  SUPABASE_ANON_KEY: "anon-key",
  SUPABASE_SERVICE_ROLE_KEY: "service-role-key",
  TURNSTILE_SECRET_KEY: "turnstile-secret",
};

Deno.test("accepts complete non-empty inbox server configuration", () => {
  assertEquals(hasRequiredInboxConfiguration(valid), true);
});

Deno.test("rejects each missing required inbox server setting", () => {
  for (const key of Object.keys(valid) as (keyof typeof valid)[]) {
    const values = { ...valid, [key]: undefined };
    assertEquals(hasRequiredInboxConfiguration(values), false);
  }
});

Deno.test("rejects empty and whitespace-only required settings", () => {
  for (const value of ["", " ", "\t\n"]) {
    assertEquals(hasRequiredInboxConfiguration({ ...valid, TURNSTILE_SECRET_KEY: value }), false);
  }
});

Deno.test("does not reject legitimate values with surrounding whitespace", () => {
  assertEquals(
    hasRequiredInboxConfiguration({ ...valid, TURNSTILE_SECRET_KEY: "  secret  " }),
    true,
  );
});
