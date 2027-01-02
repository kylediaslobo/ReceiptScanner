-- Accounts that use the app without the paid plan: the developer's own and ones they name.
-- Rows are added by hand with SQL; they are people's email addresses, so none are listed here.
create table public.free_access (
    email      text primary key check (email = lower(email)),
    note       text not null default '',
    created_at timestamptz not null default now()
);

-- Nobody reads or writes the list through the API: no policies and no grants.
alter table public.free_access enable row level security;

-- Whether the signed-in account is on the list. The app asks this after sign-in.
create or replace function public.has_free_access()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.free_access f
        join auth.users u on lower(u.email) = f.email
        where u.id = (select auth.uid())
    );
$$;

revoke all on function public.has_free_access() from public, anon;
grant execute on function public.has_free_access() to authenticated;
