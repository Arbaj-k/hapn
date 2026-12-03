-- Trigger-only function: callers must not invoke it through the exposed RPC schema.
-- PostgreSQL does not require callers to hold EXECUTE when a trigger invokes its function.
revoke execute on function public.hapn_apply_anonymous_chat_block() from public, anon, authenticated;
