# Phase 5 — Anonymous Chat Safety & Privacy

## Scope

Phase 5 adds durable block/unblock controls to Hapn Anonchat without linking an anonymous chat identity to a student's Hapn account or public profile.

- A chat participant can block another anonymous participant from Campus Lounge, Group Chat, or Ask the Community.
- Block records are private to the blocking anonymous identity; other users cannot enumerate them.
- Blocking an active one-to-one match ends the conversation and clears both participants from that match queue.
- The matching RPC excludes blocked pairs in either direction.
- Match polling preserves an existing waiting user's queue position instead of deleting and re-creating the row.
- Previously blocked authors' messages, posts and comments are hidden when the user opens the relevant room.
- A Blocked users control lists stored nicknames and lets the user unblock an entry.
- The verified student account menu on Campus Board now includes a direct Anonchat link; navigation does not pass student identity or profile fields into the anonymous chat session.
- The server validates that both identities are anonymous Auth users. Ordinary signed-in student/admin accounts cannot create blocks or use the anonymous matchmaking RPC.
- The chat keeps its dedicated Supabase Auth storage key and obtains an anonymous session; it does not read student profiles, college email, phone, roll number or account identity.

## Database change

New migration:

- `20261130230000_phase5_anonymous_chat_block_controls.sql`

It creates `public.chat_user_blocks`, owner-only RLS policies, a server-side trigger that closes a blocked active conversation, and a hardened `chat_match_start(text)` implementation.

The migration is additive. It does not alter Campus Board membership, student profiles, chat report evidence, or moderation audit history.

## Validation

- `tests/phase5-chat-block-controls.test.cjs` checks migration policy/function invariants and frontend integration.
- `tests/phase5-chat-block-controls-postgres-runtime.sql` tests block filtering, unblock/rematch behavior, active conversation termination, queue cleanup, and rejection of non-anonymous accounts against isolated PostgreSQL fixtures.
- The CI workflow runs the static checks and the isolated PostgreSQL runtime fixture.

## Activation status

This is code on the Phase 5 feature branch. No production migration has been applied, no Supabase Edge Function or secret has been changed, and no Cloudflare deployment has been triggered.

Before production activation, review the Phase 5 migration against the exact production schema, run the CI suite, and test with two disposable anonymous browser sessions. Apply the migration and deploy frontend code only after explicit approval. Do not enable anonymous chat for normal student identities or expose the block table publicly.
