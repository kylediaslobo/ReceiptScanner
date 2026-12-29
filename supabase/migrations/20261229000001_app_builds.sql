-- The app shows an "Update available" notice when a newer version exists.
--
-- An app installed from the App Store asks Apple what the newest version is, so nothing is
-- needed here for it. A test build installed from TestFlight can't: Apple doesn't publish which
-- TestFlight build is newest. So each TestFlight build is announced in this table once it has
-- been uploaded (scripts/announce-build.sh), and the app asks for the newest one.

create table public.app_builds (
    -- The build number: the run number of the "iOS TestFlight" workflow that uploaded it.
    build      int primary key check (build > 0),
    -- Apple takes a while to process an upload, so a build is announced a little in the future.
    live_from  timestamptz not null default now(),
    created_at timestamptz not null default now()
);

-- No policies: the table can't be read or written through the API, only through the function.
alter table public.app_builds enable row level security;
revoke all on public.app_builds from anon, authenticated;

-- The newest build that testers can install now, or null when none has been announced.
-- Callable without signing in, so the notice also shows on the sign-in screen.
create or replace function public.latest_app_build()
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select max(build) from public.app_builds where live_from <= now();
$$;

revoke execute on function public.latest_app_build() from public;
grant  execute on function public.latest_app_build() to anon, authenticated;
