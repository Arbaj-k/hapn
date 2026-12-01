'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const preflight = fs.readFileSync('supabase/preflight/phase2-4-production-readiness.sql', 'utf8');
const phase2 = fs.readFileSync('supabase/migrations/20261130213826_phase2_security_audit_and_feature_flags.sql', 'utf8');
const phase4 = fs.readFileSync('supabase/migrations/20261130190000_phase4_college_verification_student_profiles.sql', 'utf8');

assert.match(phase2, /create table if not exists public\.college_feature_flags/);
assert.match(preflight, /public\.college_feature_flags/);
assert.doesNotMatch(preflight, /public\.feature_flags/);
assert.match(phase4, /values \('profile-avatars','profile-avatars',true/);
assert.match(preflight, /storage\.buckets where id='profile-avatars'/);
assert.match(preflight, /storage\.buckets\.profile-avatars/);
assert.doesNotMatch(preflight, /storage\.buckets\.avatars|id='avatars'/);
console.log('Phase 2–4 production preflight object-name checks passed.');
