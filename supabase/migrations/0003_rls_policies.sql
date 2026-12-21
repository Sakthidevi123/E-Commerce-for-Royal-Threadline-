-- Royal Threadline: Row Level Security

alter table public.profiles enable row level security;
alter table public.teams enable row level security;
alter table public.products enable row level security;
alter table public.product_images enable row level security;
alter table public.product_sizes enable row level security;
alter table public.carts enable row level security;
alter table public.cart_items enable row level security;
alter table public.wishlists enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.payments enable row level security;
alter table public.store_settings enable row level security;

-- ============================================================
-- PROFILES
-- ============================================================
create policy "Users can view their own profile"
  on public.profiles for select
  using (auth.uid() = id or public.is_admin());

create policy "Users can update their own profile"
  on public.profiles for update
  using (auth.uid() = id)
  with check (auth.uid() = id and role = 'customer');

create policy "Admins can update any profile"
  on public.profiles for update
  using (public.is_admin());

-- Profile insert happens via the handle_new_user trigger (security definer),
-- so no direct insert policy is granted to end users.

-- ============================================================
-- TEAMS  (public read, admin write)
-- ============================================================
create policy "Anyone can view active teams"
  on public.teams for select
  using (is_active = true or public.is_admin());

create policy "Admins can insert teams"
  on public.teams for insert
  with check (public.is_admin());

create policy "Admins can update teams"
  on public.teams for update
  using (public.is_admin());

create policy "Admins can delete teams"
  on public.teams for delete
  using (public.is_admin());

-- ============================================================
-- PRODUCTS  (public read active, admin full access)
-- ============================================================
create policy "Anyone can view active products"
  on public.products for select
  using (is_active = true or public.is_admin());

create policy "Admins can insert products"
  on public.products for insert
  with check (public.is_admin());

create policy "Admins can update products"
  on public.products for update
  using (public.is_admin());

create policy "Admins can delete products"
  on public.products for delete
  using (public.is_admin());

-- ============================================================
-- PRODUCT IMAGES
-- ============================================================
create policy "Anyone can view product images"
  on public.product_images for select
  using (true);

create policy "Admins can manage product images"
  on public.product_images for all
  using (public.is_admin())
  with check (public.is_admin());

-- ============================================================
-- PRODUCT SIZES
-- ============================================================
create policy "Anyone can view product sizes"
  on public.product_sizes for select
  using (true);

create policy "Admins can manage product sizes"
  on public.product_sizes for all
  using (public.is_admin())
  with check (public.is_admin());

-- ============================================================
-- CARTS  (owner only)
-- ============================================================
create policy "Users can view their own cart"
  on public.carts for select
  using (auth.uid() = user_id);

create policy "Users can create their own cart"
  on public.carts for insert
  with check (auth.uid() = user_id);

create policy "Users can delete their own cart"
  on public.carts for delete
  using (auth.uid() = user_id);

-- ============================================================
-- CART ITEMS  (owner only, via parent cart)
-- ============================================================
create policy "Users can view their own cart items"
  on public.cart_items for select
  using (exists (select 1 from public.carts c where c.id = cart_id and c.user_id = auth.uid()));

create policy "Users can insert their own cart items"
  on public.cart_items for insert
  with check (exists (select 1 from public.carts c where c.id = cart_id and c.user_id = auth.uid()));

create policy "Users can update their own cart items"
  on public.cart_items for update
  using (exists (select 1 from public.carts c where c.id = cart_id and c.user_id = auth.uid()));

create policy "Users can delete their own cart items"
  on public.cart_items for delete
  using (exists (select 1 from public.carts c where c.id = cart_id and c.user_id = auth.uid()));

-- ============================================================
-- WISHLISTS  (owner only)
-- ============================================================
create policy "Users can view their own wishlist"
  on public.wishlists for select
  using (auth.uid() = user_id);

create policy "Users can add to their own wishlist"
  on public.wishlists for insert
  with check (auth.uid() = user_id);

create policy "Users can remove from their own wishlist"
  on public.wishlists for delete
  using (auth.uid() = user_id);

-- ============================================================
-- ORDERS  (owner read-only; writes happen via edge functions using
-- the service role, which bypasses RLS entirely — see place-order
-- and razorpay-verify functions)
-- ============================================================
create policy "Users can view their own orders"
  on public.orders for select
  using (auth.uid() = user_id or public.is_admin());

create policy "Admins can update orders"
  on public.orders for update
  using (public.is_admin());

-- No direct insert policy for regular users: orders must be created
-- through the place-order edge function so price/stock are validated
-- server-side and cannot be tampered with by the client.

-- ============================================================
-- ORDER ITEMS  (owner read-only via parent order)
-- ============================================================
create policy "Users can view their own order items"
  on public.order_items for select
  using (
    exists (
      select 1 from public.orders o
      where o.id = order_id and (o.user_id = auth.uid() or public.is_admin())
    )
  );

-- ============================================================
-- PAYMENTS  (admin only — internal audit log)
-- ============================================================
create policy "Admins can view payments"
  on public.payments for select
  using (public.is_admin());

-- ============================================================
-- STORE SETTINGS  (public read, admin write)
-- ============================================================
create policy "Anyone can view store settings"
  on public.store_settings for select
  using (true);

create policy "Admins can update store settings"
  on public.store_settings for update
  using (public.is_admin());

create policy "Admins can insert store settings"
  on public.store_settings for insert
  with check (public.is_admin());
