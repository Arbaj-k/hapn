import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { classifyTurnstileResponse } from "../_shared/turnstile-siteverify-response.ts";
import { readInboxJsonBody } from "../_shared/inbox-request-body.ts";
import { resolveInboxUserId } from "../_shared/inbox-auth.ts";
import { runInboxSecurityPipeline } from "../_shared/inbox-security-pipeline.ts";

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
    if (!supabaseUrl || !anonKey || !serviceRoleKey || !turnstileSecret) {
      console.error("[submit-hapn-inbox] Missing required server configuration.");
      return json({ error: "The contact form is temporarily unavailable. Please try again later." }, 503);
    }

    const turnstileToken = typeof body.turnstile_token === "string" ? body.turnstile_token.trim() : "";
    if (!turnstileToken || turnstileToken.length > 2048) return json({ error: "Complete the security check and try again." }, 400);

    const pipeline = await runInboxSecurityPipeline(
      async () => {
        const verifyBody = new URLSearchParams({ secret: turnstileSecret, response: turnstileToken });
        const clientIp = req.headers.get("CF-Connecting-IP");
        if (clientIp) verifyBody.set("remoteip", clientIp);
        const verifyResponse = await fetch(SITEVERIFY_URL, {
          method: "POST",
          headers: { "Content-Type": "application/x-www-form-urlencoded" },
          body: verifyBody,
          signal: AbortSignal.timeout(8000),
        });
        return (await classifyTurnstileResponse(verifyResponse)).kind;
      },
      async () => resolveInboxUserId(
        req.headers.get("Authorization") || "",
        anonKey,
        async (accessToken) => {
          const authClient = createClient(supabaseUrl, anonKey, {
            auth: { persistSession: false, autoRefreshToken: false },
            global: { headers: { Authorization: "Bearer " + accessToken } },
          });
          const { data, error } = await authClient.auth.getUser(accessToken);
          return { user: data.user ? { id: data.user.id } : null, error };
        },
      ),
      async (userId) => {
        const adminClient = createClient(supabaseUrl, serviceRoleKey, {
          auth: { persistSession: false, autoRefreshToken: false },
        });
        return await adminClient.rpc("submit_hapn_inbox", {
          p_user_id: userId,
          p_college_id: typeof body.p_college_id === "string" && body.p_college_id ? body.p_college_id : null,
          p_first_name: body.p_first_name,
          p_last_name: body.p_last_name,
          p_email: body.p_email,
          p_phone: body.p_phone || null,
          p_message: body.p_message,
          p_source_type: body.p_source_type || "message",
          p_source_id: body.p_source_id || null,
          p_source_label: body.p_source_label || null,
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
    const { data, error } = pipeline;

    if (error) {
      const safeMessage = /Too many messages|Enter a |Message must|Choose an active college|could not be identified|could not be found|does not match|Invalid message type/i.test(error.message)
        ? error.message : "Could not submit your message. Please check your details and try again.";
      return json({ error: safeMessage }, 400);
    }
    return json({ success: true, id: data });
  } catch (error) {
    console.error("[submit-hapn-inbox] Request failed:", error instanceof Error ? error.message : "unknown");
    return json({ error: "The request could not be completed. Please try again." }, 500);
  }
});
