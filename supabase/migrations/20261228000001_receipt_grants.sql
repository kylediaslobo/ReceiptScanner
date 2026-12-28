-- New Supabase projects no longer let the API roles read or write a table just because it exists:
-- each table has to be granted. Without this, every signed-in request for receipts is refused
-- with "permission denied for table receipts".
--
-- Row level security (the "Own receipts" policy) still limits each person to their own rows.

revoke all on public.receipts from anon, authenticated, service_role;

-- Signed-in users, through the app.
grant select, insert, update, delete on public.receipts to authenticated;

-- The cleanup-images function, which clears image_path once a photo has been deleted.
grant select, insert, update, delete on public.receipts to service_role;
