-- Atomic checkout, idempotent retries, and stock reservation expiry.
-- Existing orders and payments are retained; legacy rows have no reservation marker.

do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'orders' and column_name = 'stock_release_reason'
  ) then
    alter table public.orders add column stock_release_reason text;
    comment on column public.orders.stock_release_reason is 'created-by:0006_atomic_order_inventory';
  end if;
end;
$$;

do $$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.orders'::regclass and conname = 'orders_stock_release_reason_check') then
    alter table public.orders add constraint orders_stock_release_reason_check
      check (stock_release_reason is null or stock_release_reason in ('expired', 'cancelled', 'payment_failed'));
    comment on constraint orders_stock_release_reason_check on public.orders is 'created-by:0006_atomic_order_inventory';
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.orders'::regclass and conname = 'orders_stock_reservation_consistency_check') then
    alter table public.orders add constraint orders_stock_reservation_consistency_check
      check (
        (stock_reservation_expires_at is null or stock_reserved_at is not null)
        and (stock_released_at is null or stock_reserved_at is not null)
        and (stock_release_reason is null or stock_released_at is not null)
      );
    comment on constraint orders_stock_reservation_consistency_check on public.orders is 'created-by:0006_atomic_order_inventory';
  end if;
end;
$$;

do $$
begin
  if to_regclass('public.order_requests') is null then
    create table public.order_requests (
      user_id uuid not null references auth.users(id) on delete restrict,
      idempotency_key uuid not null,
      request_hash text not null check (request_hash ~ '^[0-9a-f]{64}$'),
      order_id uuid not null references public.orders(id) on delete restrict,
      created_at timestamptz not null default now(),
      primary key (user_id, idempotency_key)
    );
    comment on table public.order_requests is 'created-by:0006_atomic_order_inventory';
    alter table public.order_requests enable row level security;
    revoke all on public.order_requests from public, anon, authenticated;
  end if;
end;
$$;

do $$
begin
  if to_regclass('public.idx_orders_stock_reservation_expiry') is null then
    create index idx_orders_stock_reservation_expiry
      on public.orders(stock_reservation_expires_at, id)
      where stock_reserved_at is not null and stock_released_at is null;
    comment on index public.idx_orders_stock_reservation_expiry is 'created-by:0006_atomic_order_inventory';
  end if;
end;
$$;

create or replace function public.release_order_stock(p_order_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_line record;
begin
  if auth.role() is distinct from 'service_role' and not public.is_admin() then
    raise exception 'Administrator or service role required' using errcode = '42501';
  end if;
  if p_reason is null or p_reason not in ('expired', 'cancelled', 'payment_failed') then
    raise exception 'Invalid stock release reason' using errcode = '22023';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.stock_released_at is not null then
    return jsonb_build_object('released', false, 'already_released', true, 'order_id', p_order_id);
  end if;
  if v_order.stock_reserved_at is null then
    raise exception 'Order has no managed stock reservation' using errcode = '55000';
  end if;
  if v_order.payment_status = 'Paid' then
    raise exception 'Paid orders cannot release reserved stock' using errcode = '55000';
  end if;
  if p_reason = 'expired' and (
    v_order.stock_reservation_expires_at is null
    or v_order.stock_reservation_expires_at > now()
    or v_order.payment_status not in ('Pending', 'Pending Verification')
  ) then
    raise exception 'Reservation is not eligible for expiry release' using errcode = '55000';
  elsif p_reason = 'cancelled' and v_order.status <> 'Cancelled' then
    raise exception 'Only cancelled orders can release stock for cancellation' using errcode = '55000';
  elsif p_reason = 'payment_failed' and v_order.payment_status <> 'Failed' then
    raise exception 'Only failed payments can release stock' using errcode = '55000';
  end if;

  for v_line in
    select oi.product_id, oi.size, sum(oi.quantity)::integer as quantity
    from public.order_items oi
    where oi.order_id = p_order_id and oi.product_id is not null
    group by oi.product_id, oi.size
    order by oi.product_id, oi.size
  loop
    update public.product_sizes
    set stock = stock + v_line.quantity
    where product_id = v_line.product_id and size = v_line.size;
  end loop;

  update public.orders
  set stock_released_at = now(),
      stock_release_reason = p_reason,
      status = case when p_reason = 'expired' then 'Cancelled'::order_status else status end
  where id = p_order_id;

  return jsonb_build_object('released', true, 'already_released', false, 'order_id', p_order_id);
end;
$$;
comment on function public.release_order_stock(uuid, text) is 'created-by:0006_atomic_order_inventory';
revoke all on function public.release_order_stock(uuid, text) from public, anon, authenticated;
grant execute on function public.release_order_stock(uuid, text) to service_role;

create or replace function public.release_expired_order_stock(p_limit integer default 100)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order_id uuid;
  v_released integer := 0;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Service role required' using errcode = '42501';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 500 then
    raise exception 'Batch limit must be between 1 and 500' using errcode = '22023';
  end if;

  for v_order_id in
    select o.id
    from public.orders o
    where o.stock_reserved_at is not null
      and o.stock_released_at is null
      and o.stock_reservation_expires_at <= now()
      and o.payment_status in ('Pending', 'Pending Verification')
      and o.status <> 'Cancelled'
    order by o.stock_reservation_expires_at, o.id
    for update skip locked
    limit p_limit
  loop
    perform public.release_order_stock(v_order_id, 'expired');
    v_released := v_released + 1;
  end loop;

  return jsonb_build_object('released_count', v_released);
end;
$$;
comment on function public.release_expired_order_stock(integer) is 'created-by:0006_atomic_order_inventory';
revoke all on function public.release_expired_order_stock(integer) from public, anon, authenticated;
grant execute on function public.release_expired_order_stock(integer) to service_role;

create or replace function public.release_order_stock_on_terminal_transition()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.stock_reserved_at is null or new.stock_released_at is not null then
    return new;
  end if;
  if new.status = 'Cancelled' and old.status is distinct from new.status then
    perform public.release_order_stock(new.id, 'cancelled');
  elsif new.payment_status = 'Failed' and old.payment_status is distinct from new.payment_status then
    perform public.release_order_stock(new.id, 'payment_failed');
  end if;
  return new;
end;
$$;
comment on function public.release_order_stock_on_terminal_transition() is 'created-by:0006_atomic_order_inventory';

create or replace function public.guard_payment_against_released_stock()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.payment_status = 'Paid' and old.payment_status is distinct from new.payment_status then
    if new.status = 'Cancelled'
       or new.stock_released_at is not null
       or (new.stock_reserved_at is not null and new.stock_reservation_expires_at <= now()) then
      raise exception 'Payment cannot be approved after the stock reservation ended' using errcode = '55000';
    end if;
  end if;
  return new;
end;
$$;
comment on function public.guard_payment_against_released_stock() is 'created-by:0006_atomic_order_inventory';

do $$
begin
  if not exists (
    select 1 from pg_trigger
    where tgrelid = 'public.orders'::regclass
      and tgname = 'trg_orders_release_stock_on_terminal_transition'
      and not tgisinternal
  ) then
    create trigger trg_orders_release_stock_on_terminal_transition
      after update of status, payment_status on public.orders
      for each row execute function public.release_order_stock_on_terminal_transition();
    comment on trigger trg_orders_release_stock_on_terminal_transition on public.orders is 'created-by:0006_atomic_order_inventory';
  end if;
end;
$$;

do $$
begin
  if not exists (
    select 1 from pg_trigger
    where tgrelid = 'public.orders'::regclass
      and tgname = 'trg_orders_guard_payment_stock'
      and not tgisinternal
  ) then
    create trigger trg_orders_guard_payment_stock
      before update of status, payment_status on public.orders
      for each row execute function public.guard_payment_against_released_stock();
    comment on trigger trg_orders_guard_payment_stock on public.orders is 'created-by:0006_atomic_order_inventory';
  end if;
end;
$$;

create or replace function public.create_order_atomic(
  p_user_id uuid,
  p_idempotency_key uuid,
  p_items jsonb,
  p_shipping_address jsonb,
  p_payment_method payment_method,
  p_request_hash text,
  p_upi_transaction_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing public.order_requests%rowtype;
  v_line record;
  v_product record;
  v_size_stock integer;
  v_image text;
  v_unit_price numeric(10,2);
  v_line_subtotal numeric(12,2);
  v_subtotal numeric(12,2) := 0;
  v_shipping_fee numeric(10,2) := 99;
  v_free_shipping_threshold numeric(10,2) := 2999;
  v_order public.orders%rowtype;
  v_normalized_items jsonb;
  v_order_lines jsonb := '[]'::jsonb;
  v_request_hash text;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Service role required' using errcode = '42501';
  end if;
  if p_user_id is null or p_idempotency_key is null then
    raise exception 'Missing authenticated user or idempotency key' using errcode = '22023';
  end if;
  if p_payment_method is null or p_payment_method not in ('razorpay', 'manual_upi') then
    raise exception 'Unsupported payment method' using errcode = '22023';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 50 then
    raise exception 'Cart must contain between 1 and 50 lines' using errcode = '22023';
  end if;
  if p_shipping_address is null or jsonb_typeof(p_shipping_address) <> 'object' then
    raise exception 'Shipping address is invalid' using errcode = '22023';
  end if;
  if octet_length(p_shipping_address::text) > 8192
     or length(coalesce(p_upi_transaction_id, '')) > 128
     or coalesce(p_upi_transaction_id, '') ~ '[[:cntrl:]]' then
    raise exception 'Checkout details exceed allowed limits' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_items) as e(line)
    where jsonb_typeof(line) <> 'object'
       or jsonb_typeof(line->'product_id') <> 'string'
       or coalesce(line->>'product_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or jsonb_typeof(line->'size') <> 'string'
       or upper(coalesce(line->>'size', '')) not in ('S', 'M', 'L', 'XL', 'XXL')
       or jsonb_typeof(line->'quantity') <> 'number'
       or coalesce(line->>'quantity', '') !~ '^[1-9][0-9]*$'
       or (line->>'quantity')::numeric > 100
  ) then
    raise exception 'Cart contains an invalid product, size, or quantity' using errcode = '22023';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(p_items) as x(product_id uuid, size text, quantity integer)
    group by product_id, upper(size)
    having count(*) > 1
  ) then
    raise exception 'Cart contains duplicate product/size lines' using errcode = '22023';
  end if;

  if length(btrim(coalesce(p_shipping_address->>'full_name', ''))) = 0
     or length(btrim(coalesce(p_shipping_address->>'address', ''))) = 0
     or length(btrim(coalesce(p_shipping_address->>'area', ''))) = 0
     or length(btrim(coalesce(p_shipping_address->>'city', ''))) = 0
     or length(btrim(coalesce(p_shipping_address->>'state', ''))) = 0
     or right(regexp_replace(coalesce(p_shipping_address->>'phone', ''), '[^0-9]', '', 'g'), 10) !~ '^[6-9][0-9]{9}$'
     or coalesce(p_shipping_address->>'pincode', '') !~ '^[1-9][0-9]{5}$'
     or coalesce(p_shipping_address->>'email', '') !~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'Shipping details are incomplete or invalid' using errcode = '22023';
  end if;

  select jsonb_agg(jsonb_build_object(
    'product_id', lower(x.product_id::text),
    'size', upper(x.size),
    'quantity', x.quantity
  ) order by lower(x.product_id::text), upper(x.size))
  into v_normalized_items
  from jsonb_to_recordset(p_items) as x(product_id uuid, size text, quantity integer);

  if p_request_hash is null or p_request_hash !~* '^[0-9a-f]{64}$' then
    raise exception 'Invalid checkout request fingerprint' using errcode = '22023';
  end if;
  v_request_hash := lower(p_request_hash);

  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text || ':' || p_idempotency_key::text, 0));
  select * into v_existing from public.order_requests
  where user_id = p_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.request_hash <> v_request_hash then
      return jsonb_build_object('ok', false, 'error_code', 'IDEMPOTENCY_KEY_REUSED',
        'error', 'This checkout attempt has changed. Start a new order attempt.');
    end if;
    return jsonb_build_object('ok', true, 'created', false, 'order_id', v_existing.order_id);
  end if;

  select s.shipping_fee, s.free_shipping_threshold
  into v_shipping_fee, v_free_shipping_threshold
  from public.store_settings s order by s.updated_at desc limit 1;
  v_shipping_fee := coalesce(v_shipping_fee, 99);
  v_free_shipping_threshold := coalesce(v_free_shipping_threshold, 2999);

  -- Locks are acquired in stable product/size order to prevent oversell and
  -- reduce deadlocks when multiple checkouts contain the same inventory rows.
  for v_line in
    select x.product_id, upper(x.size)::size_label as size, x.quantity
    from jsonb_to_recordset(v_normalized_items) as x(product_id uuid, size text, quantity integer)
    order by x.product_id, upper(x.size)
  loop
    select p.id, p.name, p.price, p.discount_price, t.name as team_name
    into v_product
    from public.products p
    left join public.teams t on t.id = p.team_id
    where p.id = v_line.product_id and p.is_active = true
    for update of p;

    if not found then
      raise exception 'PRODUCT_UNAVAILABLE: A product in your cart is no longer available.' using errcode = 'P0001';
    end if;

    select ps.stock into v_size_stock
    from public.product_sizes ps
    where ps.product_id = v_line.product_id and ps.size = v_line.size
    for update;
    if not found or v_size_stock < v_line.quantity then
      raise exception 'OUT_OF_STOCK: % (%) does not have enough stock.', v_product.name, v_line.size using errcode = 'P0001';
    end if;

    v_unit_price := coalesce(v_product.discount_price, v_product.price);
    v_line_subtotal := round(v_unit_price * v_line.quantity, 2);
    v_subtotal := v_subtotal + v_line_subtotal;

    select pi.image_url into v_image
    from public.product_images pi
    where pi.product_id = v_product.id
    order by pi.display_order
    limit 1;

    update public.product_sizes
    set stock = stock - v_line.quantity
    where product_id = v_line.product_id and size = v_line.size and stock >= v_line.quantity;
    if not found then
      raise exception 'OUT_OF_STOCK: % (%) does not have enough stock.', v_product.name, v_line.size using errcode = 'P0001';
    end if;

    v_order_lines := v_order_lines || jsonb_build_array(jsonb_build_object(
      'product_id', v_product.id,
      'product_name', v_product.name,
      'product_image', v_image,
      'team_name', v_product.team_name,
      'size', v_line.size::text,
      'quantity', v_line.quantity,
      'unit_price', v_unit_price,
      'subtotal', v_line_subtotal
    ));

    update public.products set ordered_count = ordered_count + v_line.quantity where id = v_product.id;
  end loop;

  if v_subtotal >= v_free_shipping_threshold then
    v_shipping_fee := 0;
  end if;

  insert into public.orders (
    user_id, status, payment_method, payment_status, subtotal, shipping_fee,
    total, shipping_address, upi_transaction_id, order_channel,
    stock_reserved_at, stock_reservation_expires_at
  ) values (
    p_user_id, 'Pending', p_payment_method,
    case when p_payment_method = 'manual_upi' then 'Pending Verification'::payment_status else 'Pending'::payment_status end,
    v_subtotal, v_shipping_fee, v_subtotal + v_shipping_fee, p_shipping_address,
    nullif(btrim(p_upi_transaction_id), ''), 'storefront', now(),
    now() + case when p_payment_method = 'razorpay' then interval '30 minutes' else interval '24 hours' end
  ) returning * into v_order;

  insert into public.order_items (
    order_id, product_id, product_name, product_image, team_name,
    size, quantity, unit_price, subtotal
  )
  select v_order.id, x.product_id, x.product_name, x.product_image, x.team_name,
    x.size::size_label, x.quantity, x.unit_price, x.subtotal
  from jsonb_to_recordset(v_order_lines) as x(
    product_id uuid, product_name text, product_image text, team_name text,
    size text, quantity integer, unit_price numeric(10,2), subtotal numeric(12,2)
  );

  insert into public.order_requests(user_id, idempotency_key, request_hash, order_id)
  values (p_user_id, p_idempotency_key, v_request_hash, v_order.id);

  return jsonb_build_object('ok', true, 'created', true, 'order_id', v_order.id);
end;
$$;
comment on function public.create_order_atomic(uuid, uuid, jsonb, jsonb, payment_method, text, text) is 'created-by:0006_atomic_order_inventory';
revoke all on function public.create_order_atomic(uuid, uuid, jsonb, jsonb, payment_method, text, text) from public, anon, authenticated;
grant execute on function public.create_order_atomic(uuid, uuid, jsonb, jsonb, payment_method, text, text) to service_role;
