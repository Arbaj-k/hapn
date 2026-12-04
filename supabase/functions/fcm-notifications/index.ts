import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const ALLOWED_ORIGINS = new Set(["https://hapn.info", "https://www.hapn.info"]);
const HEADERS = {
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "Vary": "Origin",
};

function b64url(input: Uint8Array | string): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function pemToBytes(pem: string): ArrayBuffer {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}
async function googleAccessToken(serviceAccount: Record<string, string>): Promise<string> {
  if (!serviceAccount.client_email || !serviceAccount.private_key || !serviceAccount.project_id) {
    throw new Error("invalid_firebase_service_account");
  }
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = header + "." + claims;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToBytes(serviceAccount.private_key.replace(/\\n/g, "\n")),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned),
  ));
  const assertion = unsigned + "." + b64url(signature);
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
    signal: AbortSignal.timeout(10000),
  });
  const result = await response.json().catch(() => ({}));
  if (!response.ok || !result.access_token) {
    console.error("[fcm-notifications] oauth_failed", response.status, JSON.stringify(result).slice(0, 500));
    throw new Error("firebase_oauth_failed");
  }
  return String(result.access_token);
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("Origin") || "";
  const headers: Record<string, string> = { ...HEADERS };
  if (ALLOWED_ORIGINS.has(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
    headers["Access-Control-Allow-Headers"] = "authorization, apikey, content-type, x-client-info";
    headers["Access-Control-Allow-Methods"] = "POST, OPTIONS";
  }
  const respond = (body: Record<string, unknown>, status = 200) =>
    new Response(JSON.stringify(body), { status, headers });
  if (req.method === "OPTIONS") return new Response(null, { status: ALLOWED_ORIGINS.has(origin) ? 204 : 403, headers });
  if (req.method !== "POST") return respond({ error: "Method not allowed" }, 405);
  if (!ALLOWED_ORIGINS.has(origin)) return respond({ error: "Origin not allowed" }, 403);

  try {
    const authorization = req.headers.get("authorization") || "";
    const bearer = authorization.replace(/^Bearer\s+/i, "");
    if (!bearer) return respond({ error: "Authentication required" }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !anonKey || !serviceRoleKey) return respond({ error: "Server configuration missing" }, 500);

    const authClient = createClient(supabaseUrl, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: "Bearer " + bearer } },
    });
    const { data: authData, error: authError } = await authClient.auth.getUser(bearer);
    if (authError || !authData.user) return respond({ error: "Invalid session" }, 401);
    const userId = authData.user.id;
    const adminClient = createClient(supabaseUrl, serviceRoleKey, { auth: { persistSession: false, autoRefreshToken: false } });

    let body: Record<string, unknown>;
    try {
      const parsed = await req.json();
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return respond({ error: "Invalid request body" }, 400);
      body = parsed as Record<string, unknown>;
    } catch { return respond({ error: "Invalid request body" }, 400); }

    if (body.action === "register" || body.action === "unregister") {
      const token = String(body.token || "").trim();
      if (token.length < 80 || token.length > 4096) return respond({ error: "Invalid FCM token" }, 400);
      if (body.action === "unregister") {
        const { error } = await adminClient.from("fcm_device_tokens").delete().eq("user_id", userId).eq("fcm_token", token);
        if (error) throw new Error("token_unregister_failed");
        return respond({ success: true });
      }
      const { error } = await adminClient.from("fcm_device_tokens").upsert({
        user_id: userId,
        fcm_token: token,
        device_label: String(body.deviceLabel || "web").slice(0, 80),
        updated_at: new Date().toISOString(),
        last_seen_at: new Date().toISOString(),
      }, { onConflict: "fcm_token" });
      if (error) throw new Error("token_register_failed");
      return respond({ success: true, registered: true });
    }

    if (body.action === "test") {
      const { data: devices, error: tokenError } = await adminClient.from("fcm_device_tokens")
        .select("id,fcm_token").eq("user_id", userId).limit(20);
      if (tokenError) throw new Error("fcm_test_tokens_lookup_failed");
      if (!devices?.length) return respond({ success: true, sent: 0, message: "No FCM device is registered for this account yet" });
      const serviceAccountText = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
      if (!serviceAccountText) return respond({ error: "FCM service account secret is missing" }, 503);
      const serviceAccount = JSON.parse(serviceAccountText) as Record<string, string>;
      const accessToken = await googleAccessToken(serviceAccount);
      const endpoint = "https://fcm.googleapis.com/v1/projects/" + encodeURIComponent(serviceAccount.project_id) + "/messages:send";
      let sent = 0;
      let failed = 0;
      const staleIds: string[] = [];
      const results = await Promise.all(devices.map(async (device: { id: string; fcm_token: string }) => {
        const response = await fetch(endpoint, {
          method: "POST",
          headers: { "Authorization": "Bearer " + accessToken, "Content-Type": "application/json" },
          body: JSON.stringify({
            message: {
              token: device.fcm_token,
              notification: { title: "Hapn test notification", body: "Firebase push notifications are connected to this device." },
              webpush: {
                fcm_options: { link: "https://hapn.info/" },
                notification: {
                  icon: "https://hapn.info/assets/images/hapn-icon.png",
                  badge: "https://hapn.info/assets/images/hapn-icon.png"
                }
              }
            }
          }),
          signal: AbortSignal.timeout(10000)
        });
        const result = await response.json().catch(() => ({}));
        if (response.ok) return { ok: true, id: device.id };
        const errorCode = String(result?.error?.details?.[0]?.errorCode || result?.error?.status || "");
        if (errorCode === "UNREGISTERED" || errorCode === "INVALID_ARGUMENT") staleIds.push(device.id);
        console.warn("[fcm-notifications] test_send_failed", response.status, errorCode);
        return { ok: false };
      }));
      for (const item of results) item.ok ? sent++ : failed++;
      if (staleIds.length) await adminClient.from("fcm_device_tokens").delete().in("id", staleIds);
      return respond({ success: sent > 0, sent, failed, total_devices: devices.length });
    }

    if (body.action !== "send") return respond({ error: "Unsupported action" }, 400);

    const { data: claimsData, error: claimsError } = await authClient.auth.getClaims(bearer);
    if (claimsError) return respond({ error: "Could not verify administrator session" }, 401);

    const sessionId = String(claimsData?.claims?.session_id || "");
    const { data: liveSession, error: liveSessionError } = await adminClient.rpc("is_live_auth_session", {
      p_user_id: userId, p_session_id: sessionId,
    });
    if (liveSessionError) throw new Error("admin_session_validation_failed");
    if (liveSession !== true) return respond({ error: "Administrator session is no longer active. Sign in again." }, 401);

    const { data: profile, error: profileError } = await adminClient.from("profiles")
      .select("role,is_active,college_id").eq("user_id", userId).maybeSingle();
    if (profileError) throw new Error("admin_lookup_failed");
    const { data: legacyAdmin, error: legacyError } = profile
      ? { data: null, error: null }
      : await adminClient.from("admins").select("user_id,role").eq("user_id", userId).eq("role", "admin").maybeSingle();
    if (legacyError) throw new Error("legacy_admin_lookup_failed");
    const isSuper = profile?.role === "super_admin" && profile.is_active === true;
    const isCollegeAdmin = profile?.role === "college_admin" && profile.is_active === true && !!profile.college_id;
    if (!isSuper && !isCollegeAdmin && !legacyAdmin) return respond({ error: "Admin access required" }, 403);
    let mfaRequired = true;
    if (isCollegeAdmin) {
      const { data: policy, error: policyError } = await authClient.rpc("is_my_college_admin_mfa_required");
      if (policyError || typeof policy !== "boolean") return respond({ error: "College MFA policy could not be verified" }, 503);
      mfaRequired = policy;
    }
    if (mfaRequired && claimsData?.claims?.aal !== "aal2") {
      return respond({ error: "Two-step verification is required by your account security policy" }, 403);
    }

    const title = String(body.title || "").trim().slice(0, 80);
    const message = String(body.message || "").trim().slice(0, 180);
    const audience = body.audience === "all" ? "all" : body.audience === "college" ? "college" : "";
    const collegeId = String(body.collegeId || "");
    const rawUrl = String(body.url || "/");
    if (!title || !message || !audience) return respond({ error: "Title, message and audience are required" }, 400);
    if (!rawUrl.startsWith("/") || rawUrl.startsWith("//") || rawUrl.includes("\\") || /[\r\n]/.test(rawUrl)) {
      return respond({ error: "Use a valid Hapn page link" }, 400);
    }
    const target = new URL(rawUrl, "https://hapn.info");
    if (target.origin !== "https://hapn.info") return respond({ error: "Only Hapn links are allowed" }, 400);
    if (audience === "all" && !isSuper) return respond({ error: "Only super admins can notify all users" }, 403);

    let query = adminClient.from("fcm_device_tokens").select("id,user_id,fcm_token");
    if (audience === "college") {
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(collegeId)) {
        return respond({ error: "Choose a valid college" }, 400);
      }
      if (isCollegeAdmin && profile.college_id !== collegeId) return respond({ error: "You can only notify your assigned college" }, 403);
      const { data: members, error: memberError } = await adminClient.from("campus_members")
        .select("user_id").eq("college_id", collegeId);
      if (memberError) throw new Error("college_members_lookup_failed");
      const ids = (members || []).map((row: { user_id: string }) => row.user_id);
      if (!ids.length) return respond({ success: true, sent: 0, message: "No eligible campus members" });
      query = query.in("user_id", ids);
    }
    const { data: devices, error: tokenError } = await query.limit(5000);
    if (tokenError) throw new Error("fcm_tokens_lookup_failed");
    if (!devices?.length) return respond({ success: true, sent: 0, message: "No registered FCM devices yet" });

    const serviceAccountText = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
    if (!serviceAccountText) return respond({ error: "FCM service account secret is missing" }, 503);
    const serviceAccount = JSON.parse(serviceAccountText) as Record<string, string>;
    const accessToken = await googleAccessToken(serviceAccount);
    const endpoint = "https://fcm.googleapis.com/v1/projects/" + encodeURIComponent(serviceAccount.project_id) + "/messages:send";
    let sent = 0;
    let failed = 0;
    const staleIds: string[] = [];
    for (let offset = 0; offset < devices.length; offset += 20) {
      const batch = devices.slice(offset, offset + 20);
      const results = await Promise.all(batch.map(async (device: { id: string; fcm_token: string }) => {
        const response = await fetch(endpoint, {
          method: "POST",
          headers: { "Authorization": "Bearer " + accessToken, "Content-Type": "application/json" },
          body: JSON.stringify({
            message: {
              token: device.fcm_token,
              notification: { title, body: message },
              webpush: {
                fcm_options: { link: target.href },
                notification: { icon: "https://hapn.info/assets/images/hapn-icon.png", badge: "https://hapn.info/assets/images/hapn-icon.png" },
              },
            },
          }),
          signal: AbortSignal.timeout(10000),
        });
        const result = await response.json().catch(() => ({}));
        if (response.ok) return { ok: true, id: device.id };
        const errorCode = String(result?.error?.details?.[0]?.errorCode || result?.error?.status || "");
        if (errorCode === "UNREGISTERED" || errorCode === "INVALID_ARGUMENT") staleIds.push(device.id);
        console.warn("[fcm-notifications] send_failed", response.status, errorCode);
        return { ok: false };
      }));
      for (const item of results) item.ok ? sent++ : failed++;
    }
    if (staleIds.length) await adminClient.from("fcm_device_tokens").delete().in("id", staleIds);
    return respond({ success: true, sent, failed, stale_removed: staleIds.length, total_devices: devices.length });
  } catch (error) {
    console.error("[fcm-notifications] handler_error", error instanceof Error ? error.message : "unknown");
    return respond({ error: "The request could not be completed. Please try again." }, 500);
  }
});
