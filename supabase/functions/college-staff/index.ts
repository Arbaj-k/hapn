import { createClient } from "https://esm.sh/@supabase/supabase-js@2.118.0";

const ALLOWED_ORIGINS = new Set(["https://hapn.info", "https://www.hapn.info"]);
const SECURITY_HEADERS = {
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "Vary": "Origin",
};

function json(body: Record<string, unknown>, status = 200, origin = "") {
  const headers = new Headers(SECURITY_HEADERS);
  if (ALLOWED_ORIGINS.has(origin)) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, x-client-info, x-supabase-api-version");
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
  }
  return new Response(JSON.stringify(body), { status, headers });
}
function hex(bytes: Uint8Array) {
  return Array.from(bytes, value => value.toString(16).padStart(2, "0")).join("");
}
async function sha256(value: string) {
  return hex(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value))));
}
function escapeHtml(value: string) {
  return value.replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c] || ""));
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("Origin") || "";
  if (req.method === "OPTIONS") {
    return new Response(null, { status: ALLOWED_ORIGINS.has(origin) ? 204 : 403, headers: (() => {
      const h = new Headers(SECURITY_HEADERS);
      if (ALLOWED_ORIGINS.has(origin)) {
        h.set("Access-Control-Allow-Origin", origin);
        h.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, x-client-info, x-supabase-api-version");
        h.set("Access-Control-Allow-Methods", "POST, OPTIONS");
      }
      return h;
    })() });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405, origin);
  if (!ALLOWED_ORIGINS.has(origin)) return json({ error: "Origin not allowed." }, 403, origin);

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    if (!url || !anonKey) return json({ error: "Staff management is temporarily unavailable." }, 503, origin);

    const reader = req.body?.getReader();
    if (!reader) return json({ error: "Invalid request." }, 400, origin);
    const chunks: Uint8Array[] = [];
    let total = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > 4096) { await reader.cancel(); return json({ error: "Request is too large." }, 413, origin); }
      chunks.push(value);
    }
    reader.releaseLock();
    const bytes = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
    let body: Record<string, unknown>;
    try {
      const parsed: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return json({ error: "Invalid request." }, 400, origin);
      body = parsed as Record<string, unknown>;
    } catch { return json({ error: "Invalid request." }, 400, origin); }

    const bearer = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
    if (!bearer || bearer === anonKey) return json({ error: "Sign in to continue." }, 401, origin);
    const client = createClient(url, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: "Bearer " + bearer } },
    });
    const { data: userData, error: userError } = await client.auth.getUser(bearer);
    if (userError || !userData.user || userData.user.is_anonymous) return json({ error: "Your session could not be verified." }, 401, origin);

    const action = typeof body.action === "string" ? body.action : "";
    if (action === "invite") {
      const { data: policy, error: policyError } = await client.rpc("is_my_college_admin_mfa_required");
      if (policyError || typeof policy !== "boolean") return json({ error: "College MFA policy could not be verified." }, 503, origin);
      const { data: claimsData, error: claimsError } = await client.auth.getClaims(bearer);
      if (claimsError || (policy && claimsData?.claims?.aal !== "aal2")) return json({ error: "Two-step verification is required by your college." }, 403, origin);
      const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
      if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: "Enter a valid email address." }, 400, origin);
      const resendKey = Deno.env.get("RESEND_API_KEY")?.trim();
      const from = Deno.env.get("RESEND_FROM_EMAIL")?.trim();
      const siteUrl = (Deno.env.get("HAPN_SITE_URL") || "https://hapn.info").trim().replace(/\/$/, "");
      const missingEmailSettings: string[] = [];
      if (!resendKey) missingEmailSettings.push("RESEND_API_KEY");
      if (!from) missingEmailSettings.push("RESEND_FROM_EMAIL");
      if (!ALLOWED_ORIGINS.has(siteUrl)) missingEmailSettings.push("HAPN_SITE_URL (must be https://hapn.info or https://www.hapn.info)");
      if (missingEmailSettings.length) {
        console.error("[college-staff] Invitation email configuration incomplete:", missingEmailSettings.join(", "));
        return json({
          error: "Invitation email configuration is incomplete. Missing or invalid: " + missingEmailSettings.join(", ") + ". Configure these names in the production project's Edge Function secrets.",
        }, 503, origin);
      }

      const rawToken = hex(crypto.getRandomValues(new Uint8Array(32)));
      const tokenHash = await sha256(rawToken);
      const { data: issued, error: issueError } = await client.rpc("issue_college_staff_invitation", {
        p_email: email, p_token_hash: tokenHash,
      });
      if (issueError || !issued?.invitation_id) {
        console.error("[college-staff] Invitation issuance failed.", issueError?.code || "unknown");
        return json({ error: issueError?.code === "23505" ? "A staff invitation or membership already exists for this email." : "Could not create the invitation. Check your admin access and try again." }, 409, origin);
      }

      const inviteUrl = siteUrl + "/admin/accept-staff-invite.html?token=" + encodeURIComponent(rawToken);
      const html = "<div style='font-family:Arial,sans-serif;max-width:560px;margin:auto;color:#172033'>" +
        "<h2>You're invited to help manage Clubs on Hapn</h2>" +
        "<p>A College Admin has invited this email to manage Clubs for their college.</p>" +
        "<p>This invitation expires in 7 days and can be used only once by the matching verified Hapn account.</p>" +
        "<p><a href='" + escapeHtml(inviteUrl) + "' style='display:inline-block;padding:12px 18px;background:#263b75;color:white;text-decoration:none;border-radius:8px'>Review invitation</a></p>" +
        "<p>If you were not expecting this invitation, you can ignore this email.</p></div>";
      let response: Response;
      try {
        response = await fetch("https://api.resend.com/emails", {
          method: "POST",
          headers: { Authorization: "Bearer " + resendKey, "Content-Type": "application/json" },
          body: JSON.stringify({ from, to: [email], subject: "Your Hapn College Staff invitation", html }),
          signal: AbortSignal.timeout(10000),
        });
      } catch (deliveryError) {
        const { data: revoked, error: revokeError } = await client.rpc("revoke_college_staff_invitation", { p_invitation_id: issued.invitation_id });
        console.error("[college-staff] Invitation email transport failed.", deliveryError instanceof Error ? deliveryError.name : "unknown");
        const cleanupConfirmed = !revokeError && revoked === true;
        return json({ error: cleanupConfirmed
          ? "The invitation could not be delivered and was cancelled. You can safely try again."
          : "Email delivery failed and cancellation could not be confirmed. Check the invitation list before retrying." }, 502, origin);
      }
      const mailResult = await response.json().catch(() => ({}));
      if (!response.ok || !mailResult.id) {
        const { data: revoked, error: revokeError } = await client.rpc("revoke_college_staff_invitation", { p_invitation_id: issued.invitation_id });
        console.error("[college-staff] Invitation email delivery failed.", response.status);
        const cleanupConfirmed = !revokeError && revoked === true;
        return json({ error: cleanupConfirmed
          ? "The invitation could not be delivered and was cancelled. You can safely try again."
          : "Email delivery failed and cancellation could not be confirmed. Check the invitation list before retrying." }, 502, origin);
      }
      return json({ sent: true, expires_in_days: 7 }, 200, origin);
    }

    if (action === "accept") {
      const rawToken = typeof body.token === "string" ? body.token : "";
      if (!/^[a-f0-9]{64}$/.test(rawToken)) return json({ error: "This invitation link is invalid." }, 400, origin);
      const { data, error } = await client.rpc("accept_college_staff_invitation", { p_token_hash: await sha256(rawToken) });
      if (error || data?.accepted !== true) {
        console.error("[college-staff] Invitation acceptance rejected.", error?.code || "unknown");
        return json({ error: "This invitation is invalid, expired, already used, or belongs to another email." }, 403, origin);
      }
      return json({ accepted: true }, 200, origin);
    }

    if (action === "revoke_invitation") {
      const id = typeof body.invitation_id === "string" ? body.invitation_id : "";
      if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ error: "Invalid invitation." }, 400, origin);
      const { data, error } = await client.rpc("revoke_college_staff_invitation", { p_invitation_id: id });
      if (error || data !== true) return json({ error: "This invitation could not be revoked." }, 409, origin);
      return json({ revoked: true }, 200, origin);
    }

    if (action === "set_status") {
      const id = typeof body.staff_id === "string" ? body.staff_id : "";
      const status = typeof body.status === "string" ? body.status : "";
      if (!/^[0-9a-f-]{36}$/i.test(id) || !["active","suspended","revoked"].includes(status)) return json({ error: "Invalid staff update." }, 400, origin);
      const { data, error } = await client.rpc("set_college_staff_status", { p_staff_id: id, p_status: status });
      if (error || data !== true) return json({ error: "This staff access could not be updated." }, 409, origin);
      return json({ updated: true }, 200, origin);
    }

    return json({ error: "Unknown staff action." }, 400, origin);
  } catch (error) {
    console.error("[college-staff] Request failed.", error instanceof Error ? error.name : "unknown");
    return json({ error: "The request could not be completed. Please try again." }, 500, origin);
  }
});
