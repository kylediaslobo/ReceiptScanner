-- Anyone can now create an account, so what is kept is decided by age instead of by count:
-- receipt photos are deleted after a month, and receipt details after a year.
--
-- One email per account needs nothing here: Supabase Auth already refuses a second account with
-- the same email. Sign-up and the rate limits on it are settings, in supabase/config.toml.

-- 1. Photos older than a month. Replaces the "15 newest, for 14 days" rule.
drop function if exists public.receipt_images_to_purge(int, int);

-- The oldest expired photos, a batch at a time. Only the service role (the cleanup-images
-- function) may call it.
create or replace function public.expired_receipt_images(batch int default 100)
returns table (name text)
language sql
security definer
set search_path = ''
as $$
  select o.name
  from storage.objects o
  where o.bucket_id = 'receipt-images'
    and o.created_at < now() - interval '1 month'
  order by o.created_at
  limit batch;
$$;

revoke execute on function public.expired_receipt_images(int) from public, anon, authenticated;
grant  execute on function public.expired_receipt_images(int) to service_role;

-- 2. Receipt details older than a year, counted from the day they were saved.
-- Plain SQL on a schedule; it needs no Edge Function.
select cron.schedule(
  'delete-old-receipts',
  '47 3 * * *',
  $$ delete from public.receipts where created_at < now() - interval '1 year' $$
);

-- 3. The secret the nightly job shows the cleanup-images function, so nobody else can trigger it.
-- It is made here, inside the database, so it never appears in the repo, a terminal or a dashboard.
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'cleanup_secret') then
    perform vault.create_secret(
      replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
      'cleanup_secret',
      'Shown by pg_cron to the cleanup-images function'
    );
  end if;
end;
$$;

-- Lets the cleanup-images function check a caller's secret without ever reading the real one.
create or replace function public.is_cleanup_secret(candidate text)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select candidate <> '' and exists (
    select 1
    from vault.decrypted_secrets
    where name = 'cleanup_secret'
      and decrypted_secret = candidate
  );
$$;

revoke execute on function public.is_cleanup_secret(text) from public, anon, authenticated;
grant  execute on function public.is_cleanup_secret(text) to service_role;

-- 4. "Recent photos" can now hold a month of photos, so it shows more than 15.
create or replace function public.list_recent_receipt_images()
returns table (name text, created_at timestamptz)
language sql
security invoker
set search_path = ''
as $$
  select o.name, o.created_at
  from storage.objects o
  where o.bucket_id = 'receipt-images'
    and (storage.foldername(o.name))[1] = (select auth.uid())::text
  order by o.created_at desc
  limit 60;
$$;
