const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { createClient } = require('@supabase/supabase-js');

const url = process.env.SUPABASE_URL;
const anonKey = process.env.SUPABASE_ANON_KEY;
const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
assert.ok(url && anonKey && serviceKey, 'Local Supabase URL and keys are required');

function base32ToBuffer(value) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const clean = value.toUpperCase().replace(/=+$/g, '').replace(/[^A-Z2-7]/g, '');
  let bits = '';
  for (const char of clean) {
    const index = alphabet.indexOf(char);
    assert.notEqual(index, -1, 'TOTP secret must be valid Base32');
    bits += index.toString(2).padStart(5, '0');
  }
  const bytes = [];
  for (let i = 0; i + 8 <= bits.length; i += 8) bytes.push(parseInt(bits.slice(i, i + 8), 2));
  return Buffer.from(bytes);
}

function totp(secret, now = Date.now()) {
  const key = base32ToBuffer(secret);
  const counter = BigInt(Math.floor(now / 1000 / 30));
  const message = Buffer.alloc(8);
  message.writeBigUInt64BE(counter);
  const digest = crypto.createHmac('sha1', key).update(message).digest();
  const offset = digest[digest.length - 1] & 0x0f;
  const binary = ((digest[offset] & 0x7f) << 24) |
    ((digest[offset + 1] & 0xff) << 16) |
    ((digest[offset + 2] & 0xff) << 8) |
    (digest[offset + 3] & 0xff);
  return String(binary % 1000000).padStart(6, '0');
}

async function must(result, label) {
  if (result.error) throw new Error(label + ': ' + result.error.message);
  return result.data;
}

async function main() {
  const admin = createClient(url, serviceKey, { auth: { autoRefreshToken: false, persistSession: false } });
  const userClient = createClient(url, anonKey, { auth: { autoRefreshToken: false, persistSession: false } });
  const email = 'mfa-runtime-' + crypto.randomUUID() + '@hapn.test';
  const password = crypto.randomBytes(24).toString('base64url') + 'Aa1!';

  let userId;
  try {
    const created = await must(await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { test_fixture: 'admin-mfa-runtime' },
    }), 'Create local test user');
    userId = created.user.id;

    await must(await userClient.auth.signInWithPassword({ email, password }), 'Initial password sign-in');
    let aal = await must(await userClient.auth.mfa.getAuthenticatorAssuranceLevel(), 'Read initial assurance');
    assert.equal(aal.currentLevel, 'aal1', 'Password-only login must be AAL1');

    const enrollment = await must(await userClient.auth.mfa.enroll({
      factorType: 'totp',
      friendlyName: 'Hapn CI MFA runtime test',
    }), 'Enroll TOTP');
    const factorId = enrollment.id;
    const secret = enrollment.totp.secret;

    const firstChallenge = await must(await userClient.auth.mfa.challenge({ factorId }), 'Create enrollment challenge');
    await must(await userClient.auth.mfa.verify({
      factorId,
      challengeId: firstChallenge.id,
      code: totp(secret),
    }), 'Verify first TOTP enrollment');

    aal = await must(await userClient.auth.mfa.getAuthenticatorAssuranceLevel(), 'Read post-enrollment assurance');
    assert.equal(aal.currentLevel, 'aal2', 'Successful TOTP enrollment must upgrade session to AAL2');

    await must(await userClient.auth.signOut(), 'Sign out after enrollment');
    await must(await userClient.auth.signInWithPassword({ email, password }), 'Repeat password sign-in');
    aal = await must(await userClient.auth.mfa.getAuthenticatorAssuranceLevel(), 'Read repeat-login assurance');
    assert.equal(aal.currentLevel, 'aal1', 'A fresh password login must start at AAL1');
    assert.equal(aal.nextLevel, 'aal2', 'A verified TOTP factor must require AAL2');

    const factors = await must(await userClient.auth.mfa.listFactors(), 'List enrolled factors');
    const verified = (factors.totp || []).find((factor) => factor.id === factorId && factor.status === 'verified');
    assert.ok(verified, 'TOTP factor must remain verified after sign-out');

    const repeatChallenge = await must(await userClient.auth.mfa.challenge({ factorId }), 'Create repeat-login challenge');
    await must(await userClient.auth.mfa.verify({
      factorId,
      challengeId: repeatChallenge.id,
      code: totp(secret),
    }), 'Verify repeat-login TOTP');

    aal = await must(await userClient.auth.mfa.getAuthenticatorAssuranceLevel(), 'Read final assurance');
    assert.equal(aal.currentLevel, 'aal2', 'Repeat-login TOTP must upgrade session to AAL2');

    console.log('Local Supabase Auth TOTP enrollment, verification, sign-out, repeat-login challenge and AAL2 upgrade passed.');
  } finally {
    try { await userClient.auth.signOut(); } catch (_) {}
    if (userId) {
      const deleted = await admin.auth.admin.deleteUser(userId);
      if (deleted.error) throw new Error('Clean up local test user: ' + deleted.error.message);
    }
  }
}

main().catch((error) => {
  console.error(error && error.stack ? error.stack : error);
  process.exitCode = 1;
});
