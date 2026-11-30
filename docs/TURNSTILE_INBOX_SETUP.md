# Hapn public inbox Turnstile setup

This change protects the public Send a Message form with Cloudflare Turnstile. The browser only receives the public site key; the secret must remain in Supabase Edge Function secrets. The existing Cloudflare Managed widget **Hapn Public Contact Form** is reused. Its public site key is configured in `js/send-message.js`; its allowed hosts are `hapn.info` and `www.hapn.info`.

## One-time secret configuration

1. Open the existing **Hapn Public Contact Form** widget in Cloudflare and retrieve its current **Secret key** (do not put it in GitHub, HTML, JavaScript, or a public issue).
2. In Supabase Dashboard for the Hapn project, open **Edge Functions → Secrets** and add:
   - Name: `TURNSTILE_SECRET_KEY`
   - Value: the Turnstile Secret key copied from Cloudflare
4. Keep the secret out of client-side environment variables and repository files.

## Activation order

1. Review and merge the Draft PR.
2. Apply migration `20261130180000_inbox_turnstile_server_verification.sql` through the approved production migration process.
3. Deploy the `submit-hapn-inbox` Edge Function.
4. Deploy the updated Cloudflare production headers Worker so its CSP permits Turnstile scripts, frames, and connections.
5. Test an anonymous message, signed-in message, event report, and Campus Board post report. Confirm missing/invalid/expired tokens are rejected and valid submissions appear in the correct college inbox.

Until the secret, migration, Edge Function and CSP Worker are all activated, the form's new submission path is not production-ready. Do not apply only part of this sequence.
