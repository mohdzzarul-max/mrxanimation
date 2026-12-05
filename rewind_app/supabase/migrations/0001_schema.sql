-- REWIND customer commerce schema. NEW Supabase project only (never the investor app).
-- Currency: integer sen (MYR). Timestamps: timestamptz (UTC); display in Asia/Kuala_Lumpur.

create type public.payment_status as enum ('pending','paid','failed','cancelled','expired','refunded','needs_review');
create type public.fulfillment_status as enum ('unfulfilled','packing','shipped','delivered','cancelled');

create sequence public.member_seq start 128;
create sequence public.order_seq start 1;

-- ---------- identity ----------
create table public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text check (char_length(display_name) <= 120),
  phone text check (char_length(phone) <= 30),
  locale text not null default 'ms' check (locale in ('ms','en')),
  marketing_opt_in boolean not null default false,
  order_notifications boolean not null default true,
  policy_accepted_at timestamptz,
  created_at timestamptz not null default now()
);

-- Admin authority lives ONLY here (server managed). Never read from user-editable metadata.
create table public.admin_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('owner','admin','staff')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.addresses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  recipient text not null check (char_length(recipient) between 1 and 120),
  phone text not null check (char_length(phone) between 6 and 30),
  line1 text not null check (char_length(line1) between 1 and 200),
  line2 text not null default '' check (char_length(line2) <= 200),
  city text not null check (char_length(city) between 1 and 100),
  postcode text not null check (postcode ~ '^[0-9]{5}$'),
  state text not null check (state in ('Johor','Kedah','Kelantan','Melaka','Negeri Sembilan','Pahang','Perak','Perlis','Pulau Pinang','Selangor','Terengganu','Kuala Lumpur','Putrajaya','Sabah','Sarawak','Labuan')),
  created_at timestamptz not null default now()
);
create index addresses_user_idx on public.addresses(user_id);

-- ---------- catalogue ----------
create table public.products (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,80}$'),
  name text not null check (char_length(name) between 1 and 120),
  description_ms text, description_en text,
  scent_family text not null default 'woody' check (scent_family in ('woody','amber','floral','fresh','gourmand','leather')),
  accords text[] not null default '{}',
  notes_top text[] not null default '{}', notes_heart text[] not null default '{}', notes_base text[] not null default '{}',
  active boolean not null default false,   -- unpublished until owner approves
  featured boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.product_images (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  storage_path text not null,
  sort_order int not null default 0
);
create index product_images_product_idx on public.product_images(product_id, sort_order);

create table public.variants (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  size_ml int not null check (size_ml in (10,25,50,55,60,100)),
  sku text unique,
  price_sen int not null check (price_sen > 0),
  active boolean not null default false,
  unique (product_id, size_ml)
);

create table public.inventory (
  variant_id uuid primary key references public.variants(id) on delete cascade,
  on_hand int not null default 0 check (on_hand >= 0),
  reserved int not null default 0 check (reserved >= 0),
  check (reserved <= on_hand)
);

create table public.inventory_movements (
  id bigserial primary key,
  variant_id uuid not null references public.variants(id) on delete cascade,
  delta int not null,
  reason text not null check (char_length(reason) between 3 and 300),
  actor uuid references auth.users(id) on delete set null,
  order_id uuid,
  created_at timestamptz not null default now()
);
create index inventory_movements_variant_idx on public.inventory_movements(variant_id, created_at desc);

-- ---------- marketing / pricing config ----------
create table public.banners (
  id uuid primary key default gen_random_uuid(),
  title text not null, body text not null default '', cta text,
  starts_at timestamptz, ends_at timestamptz,
  active boolean not null default true,
  sort_order int not null default 0,
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);

create table public.shipping_rules (
  region text primary key check (region in ('west','sabah','sarawak','labuan')),
  fee_sen int not null check (fee_sen >= 0),
  threshold_sen int check (threshold_sen is null or threshold_sen > 0),
  active boolean not null default false
);

create table public.vouchers (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code = upper(code) and code ~ '^[A-Z0-9_-]{3,32}$'),
  kind text not null check (kind in ('fixed','percent')),
  value int not null check (value > 0 and (kind <> 'percent' or value <= 100)),
  min_spend_sen int not null default 0 check (min_spend_sen >= 0),
  max_uses int check (max_uses is null or max_uses > 0),
  per_user_limit int not null default 1 check (per_user_limit > 0),
  starts_at timestamptz, ends_at timestamptz,
  active boolean not null default false
);

create table public.app_settings (
  key text primary key,
  value jsonb not null,
  is_public boolean not null default false
);

-- ---------- orders & payments ----------
create table public.orders (
  id uuid primary key default gen_random_uuid(),
  public_order_no text not null unique,
  user_id uuid references auth.users(id) on delete set null,   -- order records retained per policy even after account deletion
  idempotency_key text not null,
  address_snapshot jsonb not null,
  subtotal_sen int not null check (subtotal_sen >= 0),
  shipping_sen int not null check (shipping_sen >= 0),
  discount_sen int not null check (discount_sen >= 0),
  total_sen int not null check (total_sen >= 0),
  currency text not null default 'MYR' check (currency = 'MYR'),
  payment_status public.payment_status not null default 'pending',
  fulfillment_status public.fulfillment_status not null default 'unfulfilled',
  voucher_id uuid references public.vouchers(id),
  review_flag text,
  expires_at timestamptz not null,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  unique (user_id, idempotency_key),
  check (total_sen = subtotal_sen - discount_sen + shipping_sen)
);
create index orders_user_idx on public.orders(user_id, created_at desc);
create index orders_status_idx on public.orders(payment_status, created_at desc);

create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  variant_id uuid references public.variants(id) on delete set null,
  name_snapshot text not null,
  size_ml int not null,
  quantity int not null check (quantity > 0 and quantity <= 20),
  unit_price_sen int not null check (unit_price_sen > 0)
);
create index order_items_order_idx on public.order_items(order_id);

create table public.stock_reservations (
  order_id uuid not null references public.orders(id) on delete cascade,
  variant_id uuid not null references public.variants(id),
  qty int not null check (qty > 0),
  state text not null default 'held' check (state in ('held','committed','released')),
  expires_at timestamptz not null,
  primary key (order_id, variant_id)
);

create table public.voucher_redemptions (
  id uuid primary key default gen_random_uuid(),
  voucher_id uuid not null references public.vouchers(id),
  user_id uuid references auth.users(id) on delete set null,
  order_id uuid not null references public.orders(id) on delete cascade,
  state text not null default 'reserved' check (state in ('reserved','consumed','released')),
  created_at timestamptz not null default now(),
  unique (voucher_id, order_id)
);

create table public.payment_attempts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  provider text not null default 'billplz',
  provider_bill_id text unique,
  payment_url text,
  amount_sen int not null check (amount_sen > 0),
  state text not null default 'creating' check (state in ('creating','created','paid','failed','cancelled','ambiguous')),
  idempotency_key text not null unique,
  created_at timestamptz not null default now()
);
create index payment_attempts_order_idx on public.payment_attempts(order_id);

-- Minimal event ledger: no raw payloads, no secrets.
create table public.payment_events (
  id bigserial primary key,
  provider_event_key text not null unique,
  attempt_id uuid references public.payment_attempts(id) on delete set null,
  received_at timestamptz not null default now(),
  processing_state text not null check (processing_state in ('received','applied','ignored','rejected')),
  outcome text
);

create table public.shipments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete cascade,
  courier text not null, tracking_no text not null,
  shipped_at timestamptz not null default now()
);

-- ---------- club ----------
create table public.members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  member_code text not null unique,
  qr_token text not null unique,          -- opaque random token; no personal data; not publicly resolvable
  joined_at timestamptz not null default now()
);

create table public.points_ledger (
  id bigserial primary key,
  member_user_id uuid not null references public.members(user_id) on delete cascade,
  order_id uuid references public.orders(id) on delete set null,
  delta int not null check (delta <> 0),
  reason text not null,
  source_key text not null unique,       -- idempotency: one award/reversal per source
  created_at timestamptz not null default now()
);

create table public.reward_rules (
  id int primary key default 1 check (id = 1),
  enabled boolean not null default false,        -- DISABLED until owner approves rules
  points_per_rm int not null default 0 check (points_per_rm >= 0),
  updated_at timestamptz not null default now()
);
insert into public.reward_rules (id) values (1);

create table public.rewards (
  id uuid primary key default gen_random_uuid(),
  title text not null, points_cost int not null check (points_cost > 0), active boolean not null default false
);

-- ---------- notifications ----------
create table public.notification_inbox (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  type text not null,
  payload jsonb not null default '{}',
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index notification_inbox_user_idx on public.notification_inbox(user_id, created_at desc);

create table public.notification_outbox (
  id bigserial primary key,
  user_id uuid references auth.users(id) on delete cascade,
  kind text not null,
  payload jsonb not null default '{}',
  dedupe_key text not null unique,        -- enqueue exactly once
  state text not null default 'queued' check (state in ('queued','sent','failed')),
  created_at timestamptz not null default now()
);

create table public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  token text not null unique,
  platform text not null check (platform in ('android','ios')),
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);

-- ---------- governance ----------
create table public.audit_log (
  id bigserial primary key,
  actor uuid,
  action text not null,
  target text,
  meta jsonb not null default '{}',
  created_at timestamptz not null default now()
);

create table public.deletion_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'requested' check (status in ('requested','processing','done','rejected')),
  requested_at timestamptz not null default now()
);

create table public.rate_limit_hits (
  key text not null, at timestamptz not null default now()
);
create index rate_limit_hits_idx on public.rate_limit_hits(key, at);
