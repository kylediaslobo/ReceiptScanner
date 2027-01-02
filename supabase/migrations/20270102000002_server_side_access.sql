-- The server now decides who may use the app, instead of taking the phone's word for it.
-- An account is served only while it has a plan the server has verified with Apple's
-- signature (recorded by the register-plan function), or is on the free-access list.

-- 1. Free access goes by account, not by email address: an address can be registered again
--    by someone else once its account is deleted, an account id can't.
alter table public.free_access add column user_id uuid references auth.users (id) on delete cascade;
update public.free_access f set user_id = u.id from auth.users u where lower(u.email) = f.email;
delete from public.free_access where user_id is null;
alter table public.free_access drop constraint free_access_pkey;
alter table public.free_access drop column email;
alter table public.free_access add primary key (user_id);

-- Supabase hands new tables a few default permissions. None of them belong here.
revoke all on public.free_access from public, anon, authenticated;

create or replace function public.has_free_access()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.free_access f where f.user_id = (select auth.uid()));
$$;

-- 2. Plans bought through the App Store, one row per subscription. Written only by the
--    register-plan function, after it has checked Apple's signature on the transaction.
create table public.plan_entitlements (
    original_transaction_id text primary key,
    user_id                 uuid not null references auth.users (id) on delete cascade,
    product_id              text not null,
    environment             text not null default '',
    expires_at              timestamptz not null,
    revoked_at              timestamptz,
    updated_at              timestamptz not null default now()
);

create index plan_entitlements_user_idx on public.plan_entitlements (user_id);

alter table public.plan_entitlements enable row level security;
revoke all on public.plan_entitlements from public, anon, authenticated;
grant select, insert, update, delete on public.plan_entitlements to service_role;

-- Records what a verified transaction says. A subscription belongs to the Apple ID that
-- bought it, so it follows whichever account last showed it. An older copy of the same
-- transaction never shortens a plan.
create or replace function public.record_plan(
    p_user uuid,
    p_original_transaction text,
    p_product text,
    p_environment text,
    p_expires timestamptz,
    p_revoked timestamptz
)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.plan_entitlements as p
        (original_transaction_id, user_id, product_id, environment, expires_at, revoked_at)
    values (p_original_transaction, p_user, p_product, p_environment, p_expires, p_revoked)
    on conflict (original_transaction_id) do update set
        user_id     = excluded.user_id,
        product_id  = excluded.product_id,
        environment = excluded.environment,
        expires_at  = greatest(p.expires_at, excluded.expires_at),
        revoked_at  = case when excluded.expires_at >= p.expires_at then excluded.revoked_at else p.revoked_at end,
        updated_at  = now();
$$;

revoke all on function public.record_plan(uuid, text, text, text, timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.record_plan(uuid, text, text, text, timestamptz, timestamptz) to service_role;

-- 3. Whether the signed-in account may use the app right now.
create or replace function public.has_access()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.free_access f where f.user_id = (select auth.uid()))
        or exists (
            select 1
            from public.plan_entitlements p
            where p.user_id = (select auth.uid())
              and p.revoked_at is null
              and p.expires_at > now()
        );
$$;

revoke all on function public.has_access() from public, anon;
grant execute on function public.has_access() to authenticated;

-- 4. Receipts and photos are served to their owner only while the account has access.
--    Nothing is deleted when a plan lapses; it is all there again once the plan is back.
--    Deleting the account still works without a plan: that goes through delete-account.
drop policy "Own receipts" on public.receipts;
create policy "Own receipts, with access" on public.receipts
    for all to authenticated
    using (user_id = (select auth.uid()) and (select public.has_access()))
    with check (user_id = (select auth.uid()) and (select public.has_access()));

drop policy "Upload own receipt images" on storage.objects;
create policy "Upload own receipt images" on storage.objects
    for insert to authenticated
    with check (
        bucket_id = 'receipt-images'
        and (storage.foldername(name))[1] = (select auth.uid())::text
        and (select public.has_access())
    );

drop policy "Read own receipt images" on storage.objects;
create policy "Read own receipt images" on storage.objects
    for select to authenticated
    using (
        bucket_id = 'receipt-images'
        and (storage.foldername(name))[1] = (select auth.uid())::text
        and (select public.has_access())
    );

drop policy "Delete own receipt images" on storage.objects;
create policy "Delete own receipt images" on storage.objects
    for delete to authenticated
    using (
        bucket_id = 'receipt-images'
        and (storage.foldername(name))[1] = (select auth.uid())::text
        and (select public.has_access())
    );
