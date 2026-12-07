-- Distributor wallet refill SMS inbox (Airtel / Jio / Vi).
-- Rows are raw operator SMS sent by the owner's Android phone or the iPhone
-- Shortcut. They never move money: the app parses them and the owner confirms
-- each one through the normal distributor-credit ("Add Balance") posting.

create table if not exists public.recharge_refill_inbox (
  id           bigserial primary key,
  shop_id      text        not null,
  sender       text        not null check (char_length(sender) between 1 and 40),
  body         text        not null check (char_length(body) between 1 and 1000),
  body_hash    text        not null,
  source       text        not null check (source in ('android', 'iphone')),
  received_at  timestamptz not null default now(),
  status       text        not null default 'pending'
                           check (status in ('pending', 'confirmed', 'dismissed')),
  note         text,
  resolved_by  text,
  resolved_at  timestamptz,
  created_at   timestamptz not null default now(),
  unique (shop_id, body_hash)
);

create index if not exists recharge_refill_inbox_shop_status
  on public.recharge_refill_inbox (shop_id, status, received_at desc);

-- One secret per shop for the iPhone Shortcut; only its SHA-256 is stored.
create table if not exists public.recharge_refill_tokens (
  shop_id     text primary key,
  token_hash  text not null unique,
  created_by  text not null,
  created_at  timestamptz not null default now()
);

alter table public.recharge_refill_inbox enable row level security;
alter table public.recharge_refill_tokens enable row level security;
revoke all on public.recharge_refill_inbox from anon, authenticated;
revoke all on public.recharge_refill_tokens from anon, authenticated;
revoke all on sequence public.recharge_refill_inbox_id_seq from anon, authenticated;
