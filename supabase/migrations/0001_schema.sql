-- Royal Threadline: Core schema
-- Run migrations in order: 0001, 0002, 0003, 0004

create extension if not exists "pgcrypto";

-- ============================================================
-- ENUMS
-- ============================================================
create type user_role as enum ('customer', 'admin');
create type order_status as enum (
  'Pending', 'Confirmed', 'Processing', 'Packed', 'Shipped',
  'Out for Delivery', 'Delivered', 'Cancelled'
);
create type payment_method as enum ('razorpay', 'manual_upi');
create type payment_status as enum ('Pending', 'Pending Verification', 'Paid', 'Failed', 'Refunded');
create type size_label as enum ('S', 'M', 'L', 'XL', 'XXL');

-- ============================================================
-- PROFILES  (mirrors auth.users, extended with app-specific fields)
-- ============================================================
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  email text not null,
  phone text,
  role user_role not null default 'customer',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================
-- TEAMS
-- ============================================================
create table public.teams (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  description text,
  image_url text,
  is_active boolean not null default true,
  display_order integer not null default 0,
  created_at timestamptz not null default now()
);

-- ============================================================
-- PRODUCTS
-- ============================================================
create table public.products (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams(id) on delete restrict,
  name text not null,
  slug text not null unique,
  description text,
  material text,
  fit text,
  care_instructions text,
  shipping_info text,
  return_info text,
  price numeric(10,2) not null check (price >= 0),
  discount_price numeric(10,2) check (discount_price is null or discount_price >= 0),
  sku text not null unique,
  is_new_arrival boolean not null default false,
  is_featured boolean not null default false,
  is_best_seller boolean not null default false,
  is_demo boolean not null default false,
  is_active boolean not null default true,
  ordered_count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index idx_products_team_id on public.products(team_id);
create index idx_products_is_active on public.products(is_active);
create index idx_products_is_new_arrival on public.products(is_new_arrival) where is_new_arrival = true;
create index idx_products_is_featured on public.products(is_featured) where is_featured = true;
create index idx_products_is_best_seller on public.products(is_best_seller) where is_best_seller = true;
create index idx_products_slug on public.products(slug);
create index idx_products_name_trgm on public.products using gin (name gin_trgm_ops);

create extension if not exists pg_trgm;

-- ============================================================
-- PRODUCT IMAGES
-- ============================================================
create table public.product_images (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  image_url text not null,
  display_order integer not null default 0,
  alt_text text
);

create index idx_product_images_product_id on public.product_images(product_id);

-- ============================================================
-- PRODUCT SIZES / STOCK
-- ============================================================
create table public.product_sizes (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  size size_label not null,
  stock integer not null default 0 check (stock >= 0),
  unique (product_id, size)
);

create index idx_product_sizes_product_id on public.product_sizes(product_id);

-- ============================================================
-- CARTS + CART ITEMS  (server-persisted cart for logged-in users)
-- ============================================================
create table public.carts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade unique,
  created_at timestamptz not null default now()
);

create table public.cart_items (
  id uuid primary key default gen_random_uuid(),
  cart_id uuid not null references public.carts(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  size size_label not null,
  quantity integer not null default 1 check (quantity > 0),
  created_at timestamptz not null default now(),
  unique (cart_id, product_id, size)
);

create index idx_cart_items_cart_id on public.cart_items(cart_id);

-- ============================================================
-- WISHLISTS
-- ============================================================
create table public.wishlists (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (user_id, product_id)
);

create index idx_wishlists_user_id on public.wishlists(user_id);

-- ============================================================
-- ORDERS + ORDER ITEMS
-- ============================================================
create table public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number text not null unique,
  user_id uuid not null references auth.users(id) on delete restrict,
  status order_status not null default 'Pending',
  payment_method payment_method not null,
  payment_status payment_status not null default 'Pending',
  razorpay_order_id text,
  razorpay_payment_id text,
  upi_utr text,
  subtotal numeric(10,2) not null default 0,
  shipping_fee numeric(10,2) not null default 0,
  total numeric(10,2) not null default 0,
  shipping_address jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index idx_orders_user_id on public.orders(user_id);
create index idx_orders_status on public.orders(status);
create index idx_orders_order_number on public.orders(order_number);
create index idx_orders_razorpay_order_id on public.orders(razorpay_order_id);

create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  product_image text,
  team_name text,
  size size_label not null,
  quantity integer not null check (quantity > 0),
  unit_price numeric(10,2) not null,
  subtotal numeric(10,2) not null
);

create index idx_order_items_order_id on public.order_items(order_id);

-- ============================================================
-- PAYMENTS  (audit log of payment gateway events)
-- ============================================================
create table public.payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  provider text not null,
  provider_reference text,
  amount numeric(10,2) not null,
  status text not null,
  raw_payload jsonb,
  created_at timestamptz not null default now()
);

create index idx_payments_order_id on public.payments(order_id);

-- ============================================================
-- STORE SETTINGS  (single-row config table)
-- ============================================================
create table public.store_settings (
  id uuid primary key default gen_random_uuid(),
  brand_name text not null default 'Royal Threadline',
  tagline text not null default 'Where Style Meets Royalty',
  phone text not null default '',
  email text not null default '',
  instagram text not null default '',
  facebook text not null default '',
  whatsapp text not null default '',
  upi_id text not null default '',
  upi_qr_url text,
  primary_color text not null default '#17332A',
  accent_color text not null default '#E5C113',
  shipping_info text not null default '',
  return_info text not null default '',
  shipping_fee numeric(10,2) not null default 99,
  free_shipping_threshold numeric(10,2) not null default 2999,
  updated_at timestamptz not null default now()
);

-- Showcase copy: production contact details and payment identifiers are intentionally omitted.

