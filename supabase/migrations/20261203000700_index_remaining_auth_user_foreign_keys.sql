-- Cover the remaining auth.users foreign keys for efficient FK checks and joins.
create index if not exists college_feature_flags_updated_by_idx
  on public.college_feature_flags (updated_by)
  where updated_by is not null;

create index if not exists hapn_inbox_replied_by_idx
  on public.hapn_inbox (replied_by)
  where replied_by is not null;
