import { createClient } from "https://esm.sh/@supabase/supabase-js@2.118.0";

const ALLOWED_ORIGINS = new Set(["https://hapn.info", "https://www.hapn.info"]);
const HEADERS = {
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "Vary": "Origin",
};

function json(body: Record<string, unknown>, status = 200, origin = "") {
  const headers = new Headers(HEADERS);
  if (ALLOWED_ORIGINS.has(origin)) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, x-client-info, x-supabase-api-version");
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
  }
  return new Response(JSON.stringify(body), { status, headers });
}

function hex(bytes: Uint8Array) {
  return Array.from(bytes, (value) => value.toString(16).padStart(2, "0")).join("");
}

async function sha256(value: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return hex(new Uint8Array(digest));
}

function escapeHtml(value: string) {
  return value.replace(/[&<>"']/g, (character) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  })[character] || "");
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("Origin") || "";
  if (req.method === "OPTIONS") {
    return new Response(null, {
      status: ALLOWED_ORIGINS.has(origin) ? 204 : 403,
      headers: (() => {
        const headers = new Headers(HEADERS);
        if (ALLOWED_ORIGINS.has(origin)) {
          headers.set("Access-Control-Allow-Origin", origin);
          headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, x-client-info, x-supabase-api-version");
          headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
        }
        return headers;
      })(),
    });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405, origin);
  if (!ALLOWED_ORIGINS.has(origin)) return json({ error: "Origin not allowed" }, 403, origin);

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anonKey || !serviceKey) {
      console.error("[college-verification] Missing Supabase server configuration.");
      return json({ error: "College verification is temporarily unavailable." }, 503, origin);
    }

    const reader = req.body?.getReader();
    if (!reader) return json({ error: "Invalid request body." }, 400, origin);
    const chunks: Uint8Array[] = [];
    let total = 0;
    try {
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        total += value.byteLength;
        if (total > 8192) {
          await reader.cancel();
          return json({ error: "Request is too large." }, 413, origin);
        }
        chunks.push(value);
      }
    } finally {
      reader.releaseLock();
    }
    const bytes = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.byteLength;
    }

    let body: Record<string, unknown>;
    try {
      const parsed: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return json({ error: "Invalid request body." }, 400, origin);
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return json({ error: "Invalid request body." }, 400, origin);
    }

    const authorization = req.headers.get("Authorization") || "";
    const bearer = authorization.replace(/^Bearer\s+/i, "").trim();
    if (!bearer || bearer === anonKey) {
      return json({ error: "Please sign in to continue." }, 401, origin);
    }

    const authClient = createClient(url, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: "Bearer " + bearer } },
    });
    const { data: authData, error: authError } = await authClient.auth.getUser(bearer);
    if (authError || !authData.user || authData.user.is_anonymous) {
      return json({ error: "Your Hapn session could not be verified. Please sign in again." }, 401, origin);
    }

    const service = createClient(url, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const action = typeof body.action === "string" ? body.action : "";

    if (action === "request") {
      if (!authData.user.email_confirmed_at) {
        return json({ error: "Verify your Hapn account email before verifying your college email." }, 403, origin);
      }
      const collegeId = typeof body.college_id === "string" ? body.college_id : "";
      const collegeEmail = typeof body.college_email === "string" ? body.college_email.trim().toLowerCase() : "";
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(collegeId)) {
        return json({ error: "Choose a valid college first." }, 400, origin);
      }
      if (collegeEmail.length < 5 || collegeEmail.length > 254 ||
          !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(collegeEmail)) {
        return json({ error: "Enter a valid college email address." }, 400, origin);
      }

      const { data: profile, error: profileError } = await service
        .from("profiles").select("role,is_active,college_id")
        .eq("user_id", authData.user.id).maybeSingle();
      if (profileError || !profile || profile.role !== "student" || !profile.is_active) {
        return json({ error: "An active student profile is required." }, 403, origin);
      }
      if (profile.college_id !== collegeId) {
        return json({ error: "Your selected college changed. Refresh your profile and try again." }, 409, origin);
      }

      const domain = collegeEmail.split("@").pop() || "";
      const [{ data: college, error: collegeError }, { data: mapping, error: mappingError }] = await Promise.all([
        service.from("colleges").select("id,name,is_active").eq("id", collegeId).maybeSingle(),
        service.from("college_email_domains").select("id").eq("college_id", collegeId).eq("domain", domain).eq("is_active", true).maybeSingle(),
      ]);
      if (collegeError || !college || !college.is_active) {
        return json({ error: "This college is not currently active on Hapn." }, 404, origin);
      }
      if (mappingError) {
        console.error("[college-verification] Domain mapping lookup failed.");
        return json({ error: "Could not check this college email. Please try again." }, 503, origin);
      }
      if (!mapping) {
        return json({
          error: "This college does not have an approved email domain yet. Use manual verification instead.",
          manual_verification_available: true,
        }, 422, origin);
      }

      const { count, error: rateError } = await service
        .from("college_verification_tokens")
        .select("token_hash", { count: "exact", head: true })
        .eq("user_id", authData.user.id)
        .gte("created_at", new Date(Date.now() - 60 * 60 * 1000).toISOString());
      if (rateError) {
        console.error("[college-verification] Rate limit lookup failed.");
        return json({ error: "Could not start verification. Please try again." }, 503, origin);
      }
      if ((count || 0) >= 3) {
        return json({ error: "You have requested too many verification emails. Try again in an hour." }, 429, origin);
      }

      const resendKey = Deno.env.get("RESEND_API_KEY");
      const from = Deno.env.get("RESEND_FROM_EMAIL");
      const siteUrl = Deno.env.get("HAPN_SITE_URL") || "https://hapn.info";
      if (!resendKey || !from || !ALLOWED_ORIGINS.has(siteUrl.replace(/\/$/, ""))) {
        return json({
          error: "College email delivery is not configured yet. You can submit a manual verification request instead.",
          manual_verification_available: true,
        }, 503, origin);
      }

      const random = new Uint8Array(32);
      crypto.getRandomValues(random);
      const rawToken = hex(random);
      const tokenHash = await sha256(rawToken);
      // Invalidate previous outstanding links without deleting their rate-limit history.
      const { error: invalidateError } = await service.from("college_verification_tokens")
        .update({ consumed_at: new Date().toISOString() })
        .eq("user_id", authData.user.id).is("consumed_at", null);
      if (invalidateError) {
        console.error("[college-verification] Previous token invalidation failed.");
        return json({ error: "Could not start verification. Please try again." }, 503, origin);
      }
      const requestedReturn = typeof body.return_to === "string" ? body.return_to : "/profile/";
      let returnPath = "/profile/";
      try {
        const candidate = new URL(requestedReturn, "https://hapn.info");
        if ((candidate.origin === "https://hapn.info" || candidate.origin === "https://www.hapn.info") &&
            (candidate.pathname === "/profile/" || candidate.pathname === "/connect/board/")) {
          returnPath = candidate.pathname;
        }
      } catch { /* Keep the safe profile default. */ }
      const { error: insertError } = await service.from("college_verification_tokens").insert({
        token_hash: tokenHash,
        user_id: authData.user.id,
        college_id: collegeId,
        college_email: collegeEmail,
        return_path: returnPath,
        expires_at: new Date(Date.now() + 30 * 60 * 1000).toISOString(),
      });
      if (insertError) {
        console.error("[college-verification] Token insert failed.");
        return json({ error: "Could not start verification. Please try again." }, 503, origin);
      }

      const verifyUrl = siteUrl.replace(/\/$/, "") + "/verify-college-email/?token=" + encodeURIComponent(rawToken);
      const safeCollege = escapeHtml(college.name);
      const safeEmail = escapeHtml(collegeEmail);
      const mail = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { Authorization: "Bearer " + resendKey, "Content-Type": "application/json" },
        body: JSON.stringify({
          from,
          to: [collegeEmail],
          subject: "Verify your college email for Hapn",
          text: "Verify your college email for " + college.name + " by opening this link within 30 minutes: " + verifyUrl,
          html: "<div style=\"font-family:Arial,sans-serif;max-width:520px;margin:auto;padding:24px;color:#111\">" +
            "<h1 style=\"font-size:24px\">Verify your college email</h1>" +
            "<p>Confirm that you belong to " + safeCollege + " using " + safeEmail + ".</p>" +
            "<p><a href=\"" + verifyUrl + "\" style=\"display:inline-block;padding:12px 18px;background:#2f45ff;color:#fff;text-decoration:none;border-radius:8px\">Verify college email</a></p>" +
            "<p>This single-use link expires in 30 minutes. If you did not request it, you can ignore this email.</p></div>",
        }),
        signal: AbortSignal.timeout(10000),
      });
      if (!mail.ok) {
        await service.from("college_verification_tokens").delete().eq("token_hash", tokenHash);
        console.error("[college-verification] Email provider rejected delivery:", mail.status);
        return json({ error: "The verification email could not be sent. Try again or use manual verification." }, 503, origin);
      }
      return json({ success: true, message: "Verification link sent. Check your college inbox." }, 200, origin);
    }

    if (action === "confirm") {
      const rawToken = typeof body.token === "string" ? body.token.trim() : "";
      if (!/^[0-9a-f]{64}$/.test(rawToken)) {
        return json({ error: "This verification link is invalid or expired." }, 400, origin);
      }
      const tokenHash = await sha256(rawToken);
      const { data, error } = await service.rpc("complete_college_email_verification", {
        p_token_hash: tokenHash,
        p_user_id: authData.user.id,
      });
      if (error || !data?.success) {
        return json({ error: "This verification link is invalid, expired, or already used. Request a new link." }, 400, origin);
      }
      return json({ success: true, college_id: data.college_id, return_path: data.return_path || "/profile/" }, 200, origin);
    }

    return json({ error: "Unsupported verification action." }, 400, origin);
  } catch (error) {
    console.error("[college-verification] Request failed:", error instanceof Error ? error.message : "unknown");
    return json({ error: "The request could not be completed. Please try again." }, 500, origin);
  }
});
