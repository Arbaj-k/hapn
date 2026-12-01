import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { isValidHapnTurnstileVerification } from "../_shared/turnstile-verification.ts";
import { classifyTurnstileResponse } from "../_shared/turnstile-siteverify-response.ts";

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
    // Enforce the body limit while reading the stream. Content-Length is optional
    // and can be omitted by chunked requests, so it must never be the only guard.
    const maxBodyBytes = 16000;
    const reader = req.body?.getReader();
    if (!reader) return json({ error: "Invalid request body." }, 400);
    const chunks: Uint8Array[] = [];
    let totalBytes = 0;
    try {
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        totalBytes += value.byteLength;
        if (totalBytes > maxBodyBytes) {
          await reader.cancel();
          return json({ error: "Request is too large." }, 413);
        }
        chunks.push(value);
      }
    } finally {
      reader.releaseLock();
    }
    const bodyBytes = new Uint8Array(totalBytes);
    let bodyOffset = 0;
    for (const chunk of chunks) {
      bodyBytes.set(chunk, bodyOffset);
      bodyOffset += chunk.byteLength;
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const turnstileSecret = Deno.env.get("TURNSTILE_SECRET_KEY");
    if (!supabaseUrl || !anonKey || !serviceRoleKey || !turnstileSecret) {
      console.error("[submit-hapn-inbox] Missing required server configuration.");
      return json({ error: "The contact form is temporarily unavailable. Please try again later." }, 503);
    }

    let body: Record<string, unknown>;
    try {
      const parsed: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bodyBytes));
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return json({ error: "Invalid request body." }, 400);
      body = parsed as Record<string, unknown>;
    } catch { return json({ error: "Invalid request body." }, 400); }

    const turnstileToken = typeof body.turnstile_token === "string" ? body.turnstile_token.trim() : "";
    if (!turnstileToken || turnstileToken.length > 2048) return json({ error: "Complete the security check and try again." }, 400);

    const verifyBody = new URLSearchParams({ secret: turnstileSecret, response: turnstileToken });
    const clientIp = req.headers.get("CF-Connecting-IP");
    if (clientIp) verifyBody.set("remoteip", clientIp);
    const verifyResponse = await fetch(SITEVERIFY_URL, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: verifyBody,
      signal: AbortSignal.timeout(8000),
    });
    const turnstileCheck = await classifyTurnstileResponse(verifyResponse);
    if (turnstileCheck.kind === "unavailable") {
      console.error("[submit-hapn-inbox] Turnstile verification service unavailable.");
      return json({ error: "Security verification is temporarily unavailable. Please try again." }, 503);
    }
    if (turnstileCheck.kind === "rejected") {
      return json({ error: "Security check failed. Please complete it again." }, 403);
    }

    const authorization = req.headers.get("Authorization") || "";
    const bearer = authorization.replace(/^Bearer\s+/i, "");
    let userId: string | null = null;
    if (bearer && bearer !== anonKey) {
      const authClient = createClient(supabaseUrl, anonKey, {
        auth: { persistSession: false, autoRefreshToken: false },
        global: { headers: { Authorization: "Bearer " + bearer } },
      });
      const { data, error } = await authClient.auth.getUser(bearer);
      if (error || !data.user) return json({ error: "Your session could not be verified. Please sign in again." }, 401);
      userId = data.user.id;
    }

    const adminClient = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data, error } = await adminClient.rpc("submit_hapn_inbox", {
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
