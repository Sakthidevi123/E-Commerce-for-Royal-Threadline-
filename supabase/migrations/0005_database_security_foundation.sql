-- Royal Threadline: additive order, review, and payment security foundation.
-- Does not remove or rewrite existing order/payment data or legacy Razorpay fields.

do $$
begin
  if to_regclass('public.rt_migration_0005_state') is null then
    create table public.rt_migration_0005_state (
      key text primary key,
      value text not null
    );
    comment on table public.rt_migration_0005_state is 'created-by:0005_database_security_foundation';
    alter table public.rt_migration_0005_state enable row level security;
    revoke all on public.rt_migration_0005_state from anon, authenticated;
  end if;
end;
$$;

-- Keep the browser's current UPI field and the original migration's upi_utr
-- compatible while applications are upgraded independently.
do $$
declare c record;
begin
  for c in select * from (values
    ('upi_transaction_id', 'text'),
    ('courier_name', 'text'),
    ('tracking_number', 'text'),
    ('tracking_url', 'text'),
    ('order_channel', 'text not null default ''storefront'''),
    ('stock_reserved_at', 'timestamptz'),
    ('stock_reservation_expires_at', 'timestamptz'),
    ('stock_released_at', 'timestamptz'),
    ('payment_rejection_reason', 'text'),
    ('payment_verified_by', 'uuid references auth.users(id) on delete set null'),
    ('payment_verified_at', 'timestamptz'),
    ('payment_evidence_id', 'uuid')
  ) as additions(column_name, definition)
  loop
    if not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'orders' and column_name = c.column_name
    ) then
      execute format('alter table public.orders add column %I %s', c.column_name, c.definition);
      execute format('comment on column public.orders.%I is %L', c.column_name, 'created-by:0005_database_security_foundation');
    end if;
  end loop;
end;
$$;

-- The baseline migration names this column upi_utr; preserve it for old clients.
update public.orders
set upi_transaction_id = coalesce(nullif(upi_transaction_id, ''), upi_utr),
    upi_utr = coalesce(nullif(upi_utr, ''), upi_transaction_id)
where upi_transaction_id is distinct from upi_utr;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.orders'::regclass
      and conname = 'orders_order_channel_check'
  ) then
    alter table public.orders add constraint orders_order_channel_check
      check (order_channel in ('storefront', 'whatsapp'));
    comment on constraint orders_order_channel_check on public.orders is 'created-by:0005_database_security_foundation';
  end if;
end;
$$;

create or replace function public.sync_order_upi_reference()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    new.upi_transaction_id := coalesce(nullif(new.upi_transaction_id, ''), new.upi_utr);
    new.upi_utr := coalesce(nullif(new.upi_utr, ''), new.upi_transaction_id);
  elsif new.upi_transaction_id is distinct from old.upi_transaction_id then
    new.upi_utr := new.upi_transaction_id;
  elsif new.upi_utr is distinct from old.upi_utr then
    new.upi_transaction_id := new.upi_utr;
  end if;
  return new;
end;
$$;
comment on function public.sync_order_upi_reference() is 'created-by:0005_database_security_foundation';

do $$
begin
  if not exists (
    select 1 from pg_trigger
    where tgrelid = 'public.orders'::regclass
      and tgname = 'trg_orders_sync_upi_reference'
      and not tgisinternal
  ) then
    create trigger trg_orders_sync_upi_reference
      before insert or update of upi_utr, upi_transaction_id on public.orders
      for each row execute function public.sync_order_upi_reference();
    comment on trigger trg_orders_sync_upi_reference on public.orders is 'created-by:0005_database_security_foundation';
  end if;
end;
$$;

do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'store_settings' and column_name = 'upi_payee_name'
  ) then
    alter table public.store_settings add column upi_payee_name text not null default '';
    comment on column public.store_settings.upi_payee_name is 'created-by:0005_database_security_foundation';
  end if;
end;
$$;

-- Private metadata only: screenshot bytes remain in private Storage, never here.
do $$
begin
  if to_regclass('public.payment_evidence') is null then
    create table public.payment_evidence (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  uploaded_by uuid not null references auth.users(id) on delete restrict,
  storage_path text not null unique,
  original_filename text not null,
  content_type text not null check (content_type in ('image/jpeg', 'image/png', 'image/webp')),
  file_size_bytes bigint not null check (file_size_bytes between 1 and 5242880),
  upi_reference text,
      uploaded_at timestamptz not null default now()
    );
    comment on table public.payment_evidence is 'created-by:0005_database_security_foundation';
  end if;
end;
$$;

create index if not exists idx_payment_evidence_order_uploaded
  on public.payment_evidence(order_id, uploaded_at desc);
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.orders'::regclass
      and conname = 'orders_payment_evidence_id_fkey'
  ) then
    alter table public.orders add constraint orders_payment_evidence_id_fkey
      foreign key (payment_evidence_id) references public.payment_evidence(id) on delete set null;
    comment on constraint orders_payment_evidence_id_fkey on public.orders is 'created-by:0005_database_security_foundation';
  end if;
end;
$$;
alter table public.payment_evidence enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'payment_evidence' and policyname = 'rt_payment_evidence_owner_read') then
    create policy rt_payment_evidence_owner_read on public.payment_evidence
      for select to authenticated
      using (exists (select 1 from public.orders o where o.id = order_id and o.user_id = auth.uid()));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'payment_evidence' and policyname = 'rt_payment_evidence_admin_read') then
    create policy rt_payment_evidence_admin_read on public.payment_evidence
      for select to authenticated using (public.is_admin());
  end if;
end;
$$;

-- The service role / trusted Edge Functions create evidence metadata. Clients
-- cannot forge metadata rows or write verification audit records directly.
do $$
begin
  if to_regclass('public.payment_verification_events') is null then
    create table public.payment_verification_events (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  evidence_id uuid references public.payment_evidence(id) on delete set null,
  action text not null check (action in ('approved', 'rejected')),
  previous_payment_status payment_status not null,
  new_payment_status payment_status not null,
  reason text,
  actor_id uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint payment_verification_rejection_reason_check
    check (action <> 'rejected' or length(btrim(coalesce(reason, ''))) > 0)
    );
    comment on table public.payment_verification_events is 'created-by:0005_database_security_foundation';
  end if;
end;
$$;

create index if not exists idx_payment_verification_events_order_created
  on public.payment_verification_events(order_id, created_at desc);
alter table public.payment_verification_events enable row level security;
do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'payment_verification_events' and policyname = 'rt_payment_verification_events_admin_read') then
    create policy rt_payment_verification_events_admin_read on public.payment_verification_events
      for select to authenticated using (public.is_admin());
  end if;
end;
$$;

-- Atomic admin decision foundation. No client-supplied role/status is trusted;
-- public.is_admin() reads the authenticated profile role. State can transition
-- only once from Pending Verification for a manual UPI order.
create or replace function public.admin_verify_manual_upi_payment(
  p_order_id uuid,
  p_action text,
  p_reason text default null,
  p_evidence_id uuid default null
)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_updated public.orders%rowtype;
  v_new_status payment_status;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  if p_action is null or p_action not in ('approved', 'rejected') then
    raise exception 'Invalid verification action' using errcode = '22023';
  end if;
  if p_action = 'rejected' and length(btrim(coalesce(p_reason, ''))) = 0 then
    raise exception 'A rejection reason is required' using errcode = '22023';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if v_order.payment_method <> 'manual_upi' or v_order.payment_status <> 'Pending Verification' then
    raise exception 'Order is not awaiting manual UPI verification' using errcode = '55000';
  end if;
  if p_evidence_id is not null and not exists (
    select 1 from public.payment_evidence e
    where e.id = p_evidence_id and e.order_id = p_order_id
  ) then
    raise exception 'Payment evidence does not belong to this order' using errcode = '22023';
  end if;

  v_new_status := case when p_action = 'approved' then 'Paid'::payment_status else 'Failed'::payment_status end;
  update public.orders
  set payment_status = v_new_status,
      status = case when p_action = 'approved' and status = 'Pending' then 'Confirmed'::order_status else status end,
      payment_rejection_reason = case when p_action = 'rejected' then btrim(p_reason) else null end,
      payment_verified_by = auth.uid(),
      payment_verified_at = now(),
      payment_evidence_id = coalesce(p_evidence_id, payment_evidence_id)
  where id = p_order_id
  returning * into v_updated;

  insert into public.payment_verification_events (
    order_id, evidence_id, action, previous_payment_status,
    new_payment_status, reason, actor_id
  ) values (
    p_order_id, p_evidence_id, p_action, v_order.payment_status,
    v_new_status, case when p_action = 'rejected' then btrim(p_reason) else null end,
    auth.uid()
  );
  return v_updated;
end;
$$;
comment on function public.admin_verify_manual_upi_payment(uuid, text, text, uuid) is 'created-by:0005_database_security_foundation';
revoke all on function public.admin_verify_manual_upi_payment(uuid, text, text, uuid) from public, anon;
grant execute on function public.admin_verify_manual_upi_payment(uuid, text, text, uuid) to authenticated;

-- A separate private bucket; existing public product-image access is untouched.
with created_bucket as (
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('payment-evidence', 'payment-evidence', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
  on conflict (id) do nothing
  returning id
)
insert into public.rt_migration_0005_state(key, value)
select 'payment_evidence_bucket_created', 'true' from created_bucket
on conflict (key) do nothing;

do $$
begin
  if exists (select 1 from storage.buckets where id = 'payment-evidence' and public) then
    raise exception 'payment-evidence bucket already exists as public; review it before applying this migration';
  end if;
end;
$$;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'rt_payment_evidence_owner_read') then
    create policy rt_payment_evidence_owner_read on storage.objects
      for select to authenticated using (
        bucket_id = 'payment-evidence'
        and (storage.foldername(name))[1] = auth.uid()::text
        and exists (
          select 1 from public.orders o
          where o.id::text = (storage.foldername(name))[2] and o.user_id = auth.uid()
        )
      );
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'rt_payment_evidence_admin_read') then
    create policy rt_payment_evidence_admin_read on storage.objects
      for select to authenticated using (bucket_id = 'payment-evidence' and public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'rt_payment_evidence_owner_upload') then
    create policy rt_payment_evidence_owner_upload on storage.objects
      for insert to authenticated with check (
        bucket_id = 'payment-evidence'
        and (storage.foldername(name))[1] = auth.uid()::text
        and array_length(storage.foldername(name), 1) = 2
        and name ~* '\.(jpe?g|png|webp)$'
        and metadata->>'mimetype' in ('image/jpeg', 'image/png', 'image/webp')
        and (metadata->>'size')::bigint between 1 and 5242880
        and exists (
          select 1 from public.orders o
          where o.id::text = (storage.foldername(name))[2]
            and o.user_id = auth.uid()
            and o.payment_status = 'Pending Verification'
        )
      );
  end if;
end;
$$;

-- Recreate the reviews table only when absent; mark ownership so rollback never
-- drops a pre-existing live table. Existing customer review workflow is retained.
do $$
begin
  if to_regclass('public.reviews') is null then
    create table public.reviews (
      id uuid primary key default gen_random_uuid(),
      user_id uuid references auth.users(id) on delete set null,
      customer_name text not null,
      customer_email text,
      rating integer not null check (rating between 1 and 5),
      review_text text not null,
      display_order integer not null default 999,
      is_visible boolean not null default false,
      status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );
    comment on table public.reviews is 'created-by:0005_database_security_foundation';
  end if;
end;
$$;

-- Older deployed review tables may be missing fields used by the existing UI.
do $$
declare c record;
begin
  for c in select * from (values
    ('user_id', 'uuid references auth.users(id) on delete set null'),
    ('customer_name', 'text not null default '''''),
    ('customer_email', 'text'),
    ('rating', 'integer not null default 5'),
    ('review_text', 'text not null default '''''),
    ('display_order', 'integer not null default 999'),
    ('is_visible', 'boolean not null default false'),
    ('status', 'text not null default ''pending'''),
    ('created_at', 'timestamptz not null default now()'),
    ('updated_at', 'timestamptz not null default now()')
  ) as additions(column_name, definition)
  loop
    if not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'reviews' and column_name = c.column_name
    ) then
      execute format('alter table public.reviews add column %I %s', c.column_name, c.definition);
      execute format('comment on column public.reviews.%I is %L', c.column_name, 'created-by:0005_database_security_foundation');
    end if;
  end loop;
end;
$$;

do $$
begin
  if obj_description('public.reviews'::regclass, 'pg_class') = 'created-by:0005_database_security_foundation' then
    create index if not exists idx_reviews_public_order
      on public.reviews(is_visible, status, created_at desc);
  end if;
end;
$$;
alter table public.reviews enable row level security;
do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'reviews' and policyname = 'rt_reviews_public_approved_read') then
    create policy rt_reviews_public_approved_read on public.reviews
      for select to anon, authenticated using (is_visible = true and status = 'approved');
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'reviews' and policyname = 'rt_reviews_admin_read') then
    create policy rt_reviews_admin_read on public.reviews
      for select to authenticated using (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'reviews' and policyname = 'rt_reviews_customer_insert') then
    create policy rt_reviews_customer_insert on public.reviews
      for insert to authenticated with check (
        user_id = auth.uid() and status = 'pending' and is_visible = false
      );
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'reviews' and policyname = 'rt_reviews_admin_manage') then
    create policy rt_reviews_admin_manage on public.reviews
      for all to authenticated using (public.is_admin()) with check (public.is_admin());
  end if;
end;
$$;
