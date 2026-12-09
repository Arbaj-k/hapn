import { createClient } from "https://esm.sh/@supabase/supabase-js@2.118.0";

const ALLOWED_ORIGINS = new Set(["https://hapn.info", "https://www.hapn.info"]);
const HEADERS = {
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "Vary": "Origin",
};
function response(body: Record<string, unknown>, status = 200, origin = "") {
  const headers = new Headers(HEADERS);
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
    const headers = new Headers(HEADERS);
    if (!ALLOWED_ORIGINS.has(origin)) return new Response(null, { status: 403, headers });
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, x-client-info, x-supabase-api-version");
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
    return new Response(null, { status: 204, headers });
  }
  if (req.method !== "POST") return response({ error: "Method not allowed." }, 405, origin);
  if (!ALLOWED_ORIGINS.has(origin)) return response({ error: "Origin not allowed." }, 403, origin);

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anonKey) return response({ error: "Club account service is unavailable." }, 503, origin);
    const rawBody = await req.text();
    if (rawBody.length > 4096) return response({ error: "Request is too large." }, 413, origin);
    let body: Record<string, unknown>;
    try {
      const parsed: unknown = JSON.parse(rawBody);
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return response({ error: "Invalid request." }, 400, origin);
      body = parsed as Record<string, unknown>;
    } catch { return response({ error: "Invalid request." }, 400, origin); }

    const bearer = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
    if (!bearer || bearer === anonKey) return response({ error: "Sign in to continue." }, 401, origin);
    const client = createClient(url, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: "Bearer " + bearer } },
    });
    const { data: userData, error: userError } = await client.auth.getUser(bearer);
    if (userError || !userData.user || userData.user.is_anonymous) return response({ error: "Your session could not be verified." }, 401, origin);
    const action = typeof body.action === "string" ? body.action : "";

    if (action === "invite") {
      if (!serviceKey) return response({ error: "Club invitation service is not configured." }, 503, origin);
      const { data: claimsData, error: claimsError } = await client.auth.getClaims(bearer);
      if (claimsError || claimsData?.claims?.aal !== "aal2") return response({ error: "Two-step verification is required to invite a club account." }, 403, origin);
      const { data: collegeId, error: adminError } = await client.rpc("club_invitation_college_id");
      if (adminError || typeof collegeId !== "string") return response({ error: "College Admin access could not be verified." }, 403, origin);

      const clubId = typeof body.club_id === "string" ? body.club_id : "";
      if (!/^[0-9a-f-]{36}$/i.test(clubId)) return response({ error: "Choose a valid club." }, 400, origin);
      const { data: club, error: clubError } = await client.from("clubs")
        .select("id,name,college_id,status")
        .eq("id", clubId).eq("college_id", collegeId).maybeSingle();
      if (clubError || !club || club.status !== "approved") return response({ error: "Only an approved club in your college can receive an account invitation." }, 403, origin);

      const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
      if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return response({ error: "Enter a valid email address." }, 400, origin);
      const resendKey = Deno.env.get("RESEND_API_KEY");
      const from = Deno.env.get("RESEND_FROM_EMAIL");
      const siteUrl = (Deno.env.get("HAPN_SITE_URL") || "https://hapn.info").replace(/\/$/, "");
      if (!resendKey || !from || !ALLOWED_ORIGINS.has(siteUrl)) return response({ error: "Club invitation email is not configured yet." }, 503, origin);

      const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
      const rawToken = hex(crypto.getRandomValues(new Uint8Array(32)));
      const tokenHash = await sha256(rawToken);
      const { error: revokePreviousError } = await admin.from("club_account_invitations").update({ status: "revoked" })
        .eq("club_id", clubId).eq("email", email).eq("status", "pending");
      if (revokePreviousError) {
        console.error("[club-account] Previous invitation cleanup failed.", revokePreviousError.code || "unknown");
        return response({ error: "The previous invitation could not be safely replaced. Check the club's invitation state before retrying." }, 503, origin);
      }
      const { data: invitation, error: insertError } = await admin.from("club_account_invitations").insert({
        club_id: clubId, email, token_hash: tokenHash, invited_by: userData.user.id,
        expires_at: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(),
      }).select("id").single();
      if (insertError || !invitation?.id) {
        console.error("[club-account] Invitation insert failed.", insertError?.code || "unknown");
        return response({ error: "Could not create the club invitation. Check your admin access and try again." }, 409, origin);
      }

      const inviteUrl = siteUrl + "/club/accept-invite.html?token=" + encodeURIComponent(rawToken);
      const html = "<div style='font-family:Arial,sans-serif;max-width:560px;margin:auto;color:#172033'>" +
        "<h2>You're invited to manage " + escapeHtml(club.name) + " on Hapn</h2>" +
        "<p>A College Admin has invited this email to manage events for this club.</p>" +
        "<p>This invitation expires in 7 days and can be used once by the matching verified Hapn account. Any valid email address is accepted; a college email is not required.</p>" +
        "<p><a href='" + escapeHtml(inviteUrl) + "' style='display:inline-block;padding:12px 18px;background:#263b75;color:white;text-decoration:none;border-radius:8px'>Accept club invitation</a></p>" +
        "<p>If you were not expecting this invitation, you can ignore this email.</p></div>";
      let mailResponse: Response;
      try {
        mailResponse = await fetch("https://api.resend.com/emails", {
          method: "POST",
          headers: { Authorization: "Bearer " + resendKey, "Content-Type": "application/json" },
          body: JSON.stringify({ from, to: [email], subject: "Manage " + club.name + " events on Hapn", html }),
          signal: AbortSignal.timeout(10000),
        });
      } catch (mailError) {
        const { error: cancelError } = await admin.from("club_account_invitations").update({ status: "revoked" }).eq("id", invitation.id);
        console.error("[club-account] Email transport failed.", mailError instanceof Error ? mailError.name : "unknown");
        return response({ error: cancelError
          ? "Email delivery failed and invitation cancellation could not be confirmed. Ask the College Admin to check the invitation before retrying."
          : "The invitation email could not be delivered. The invitation was cancelled; you can try again." }, 502, origin);
      }
      const mailResult = await mailResponse.json().catch(() => ({}));
      if (!mailResponse.ok || !mailResult.id) {
        const { error: cancelError } = await admin.from("club_account_invitations").update({ status: "revoked" }).eq("id", invitation.id);
        console.error("[club-account] Email delivery rejected.", mailResponse.status);
        return response({ error: cancelError
          ? "Email delivery failed and invitation cancellation could not be confirmed. Ask the College Admin to check the invitation before retrying."
          : "The invitation email could not be delivered. The invitation was cancelled; you can try again." }, 502, origin);
      }
      return response({ sent: true, expires_in_days: 7 }, 200, origin);
    }

    if (action === "accept") {
      const rawToken = typeof body.token === "string" ? body.token : "";
      if (!/^[a-f0-9]{64}$/.test(rawToken)) return response({ error: "This invitation link is invalid." }, 400, origin);
      const { data, error } = await client.rpc("accept_club_account_invitation", { p_token_hash: await sha256(rawToken) });
      if (error || data?.accepted !== true) {
        console.error("[club-account] Invitation acceptance rejected.", error?.code || "unknown");
        return response({ error: "This invitation is invalid, expired, already used, or belongs to another email." }, 403, origin);
      }
      return response({ accepted: true, club_id: data.club_id }, 200, origin);
    }
    return response({ error: "Unknown club account action." }, 400, origin);
  } catch (error) {
    console.error("[club-account] Request failed.", error instanceof Error ? error.name : "unknown");
    return response({ error: "The request could not be completed. Please try again." }, 500, origin);
  }
});
