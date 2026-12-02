import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { classifyTurnstileResponse } from "../_shared/turnstile-siteverify-response.ts";
import { readInboxJsonBody } from "../_shared/inbox-request-body.ts";
import { resolveInboxUserId } from "../_shared/inbox-auth.ts";
import { runInboxSecurityPipeline } from "../_shared/inbox-security-pipeline.ts";
import { parseInboxPayload } from "../_shared/inbox-payload.ts";
import { classifyInboxRpcFailure } from "../_shared/inbox-rpc-error.ts";
import { isInboxSubmissionId } from "../_shared/inbox-rpc-result.ts";
import { hasRequiredInboxConfiguration } from "../_shared/inbox-config.ts";

const ALLOWED_ORIGINS = new Set(["https://hapn.info", "https://www.hapn.info"]);
const SITEVERIFY_URL = "https://challenges.cloudflare.com/turnstile/v0/siteverify";
const SECURITY_HEADERS = {
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
  "Cache-Control": "no-store",
  "Referrer-Policy": "strict-origin-when-cross-origin",
};

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("Origin") || "";
  const headers: Record<string, string> = {
    ...SECURITY_HEADERS, "Content-Type": "application/json", "Vary": "Origin",
  };
  if (ALLOWED_ORIGINS.has(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
    headers["Access-Control-Allow-Headers"] = "authorization, apikey, content-type, x-client-info, x-supabase-api-version";
    headers["Access-Control-Allow-Methods"] = "POST, OPTIONS";
  }
  const json = (body: Record<string, unknown>, status = 200) =>
    new Response(JSON.stringify(body), { status, headers });
  if (req.method === "OPTIONS") return new Response(null, { status: ALLOWED_ORIGINS.has(origin) ? 204 : 403, headers });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  if (!ALLOWED_ORIGINS.has(origin)) return json({ error: "Origin not allowed" }, 403);

  try {
    const parsedBody = await readInboxJsonBody(req.body, 16000);
    if (!parsedBody.ok) return json({ error: parsedBody.error }, parsedBody.status);
    const body = parsedBody.body;

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const turnstileSecret = Deno.env.get("TURNSTILE_SECRET_KEY");
    const inboxConfig = {
      SUPABASE_URL: supabaseUrl,
      SUPABASE_ANON_KEY: anonKey,
      SUPABASE_SERVICE_ROLE_KEY: serviceRoleKey,
      TURNSTILE_SECRET_KEY: turnstileSecret,
    };
    if (!hasRequiredInboxConfiguration(inboxConfig)) {
      console.error("[submit-hapn-inbox] Missing required server configuration.");
      return json({ error: "The contact form is temporarily unavailable. Please try again later." }, 503);
    }

    const turnstileToken = typeof body.turnstile_token === "string" ? body.turnstile_token.trim() : "";
    if (!turnstileToken || turnstileToken.length > 2048) return json({ error: "Complete the security check and try again." }, 400);

    const payloadInput = { ...body };
    delete payloadInput.turnstile_token;
    const payloadResult = parseInboxPayload(payloadInput);
    if (!payloadResult.ok) return json({ error: payloadResult.error }, 400);
    const payload = payloadResult.payload;

    const pipeline = await runInboxSecurityPipeline(
      async () => {
        try {
          const verifyBody = new URLSearchParams({ secret: inboxConfig.TURNSTILE_SECRET_KEY, response: turnstileToken });
          const clientIp = req.headers.get("CF-Connecting-IP");
          if (clientIp) verifyBody.set("remoteip", clientIp);
          const verifyResponse = await fetch(SITEVERIFY_URL, {
            method: "POST",
            headers: { "Content-Type": "application/x-www-form-urlencoded" },
            body: verifyBody,
            signal: AbortSignal.timeout(8000),
          });
          return (await classifyTurnstileResponse(verifyResponse)).kind;
        } catch {
          return "unavailable" as const;
        }
      },
      async () => resolveInboxUserId(
        req.headers.get("Authorization") || "",
        inboxConfig.SUPABASE_ANON_KEY,
        async (accessToken) => {
          const authClient = createClient(inboxConfig.SUPABASE_URL, inboxConfig.SUPABASE_ANON_KEY, {
            auth: { persistSession: false, autoRefreshToken: false },
            global: { headers: { Authorization: "Bearer " + accessToken } },
          });
          const { data, error } = await authClient.auth.getUser(accessToken);
          return { user: data.user ? { id: data.user.id } : null, error };
        },
      ),
      async (userId) => {
        const adminClient = createClient(inboxConfig.SUPABASE_URL, inboxConfig.SUPABASE_SERVICE_ROLE_KEY, {
          auth: { persistSession: false, autoRefreshToken: false },
          global: {
            fetch: (input, init) => fetch(input, {
              ...init,
              signal: init?.signal ?? AbortSignal.timeout(10000),
            }),
          },
        });
        return await adminClient.rpc("submit_hapn_inbox_idempotent", {
          p_user_id: userId,
          ...payload,
        });
      },
    );
    if (pipeline.kind === "turnstile-unavailable") {
      console.error("[submit-hapn-inbox] Turnstile verification service unavailable.");
      return json({ error: "Security verification is temporarily unavailable. Please try again." }, 503);
    }
    if (pipeline.kind === "turnstile-rejected") {
      return json({ error: "Security check failed. Please complete it again." }, 403);
    }
    if (pipeline.kind === "auth-rejected") {
      return json({ error: "Your session could not be verified. Please sign in again." }, 401);
    }
    if (pipeline.kind === "rpc-unavailable") {
      console.error("[submit-hapn-inbox] Privileged submission service unavailable.");
      return json({ error: "The request could not be completed right now. Please try again." }, 503);
    }
    const { data, error } = pipeline;

    if (!error && !isInboxSubmissionId(data)) {
      console.error("[submit-hapn-inbox] RPC returned an invalid submission identifier.");
      return json({ error: "The request could not be completed. Please try again." }, 502);
    }

    if (error) {
      const failure = classifyInboxRpcFailure(error);
      return json({ error: failure.message }, failure.status);
    }
    return json({ success: true, id: data });
  } catch (error) {
    console.error("[submit-hapn-inbox] Request failed:", error instanceof Error ? error.message : "unknown");
    return json({ error: "The request could not be completed. Please try again." }, 500);
  }
});
