-- 1. A description for each receipt: the reason for the expense, typed by the user. Optional.
alter table public.receipts
    add column description text not null default '' check (char_length(description) <= 500);

-- save_receipt also stores the description. An older build of the app doesn't send one, and
-- when it edits a receipt the description already saved is left alone.
create or replace function public.save_receipt(p_receipt jsonb)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
    r    public.receipts := jsonb_populate_record(null::public.receipts, p_receipt);
    v_id uuid := r.id;
begin
    if v_id is null then
        insert into public.receipts (expense_date, nature_of_expense, company, names, amount, image_path, description)
        values (r.expense_date, r.nature_of_expense, r.company, r.names, r.amount, r.image_path, coalesce(r.description, ''))
        returning id into v_id;
    else
        update public.receipts set
            expense_date      = r.expense_date,
            nature_of_expense = r.nature_of_expense,
            company           = r.company,
            names             = r.names,
            amount            = r.amount,
            image_path        = r.image_path,
            description       = case
                                    when jsonb_exists(p_receipt, 'description') then coalesce(r.description, '')
                                    else description
                                end
        where id = v_id;

        if not found then
            raise exception 'Receipt % not found', v_id using errcode = 'P0002';
        end if;
    end if;

    return v_id;
end;
$$;

-- 2. Nothing a person saved is deleted on a timer any more. Receipts and their photos stay until
-- the person deletes them in the app, which reminds them on the 1st of each month.
select cron.unschedule(jobid) from cron.job where jobname = 'delete-old-receipts';

-- The nightly photo job stays, but only as housekeeping: it removes photos that no receipt
-- points to (the receipt was deleted, or was never saved), once they are a week old. A photo
-- that still belongs to a receipt is never touched. The function keeps its old name because the
-- deployed cleanup-images function calls it by that name.
create or replace function public.expired_receipt_images(batch int default 100)
returns table (name text)
language sql
security definer
set search_path = ''
as $$
  select o.name
  from storage.objects o
  where o.bucket_id = 'receipt-images'
    and o.created_at < now() - interval '7 days'
    and not exists (select 1 from public.receipts r where r.image_path = o.name)
  order by o.created_at
  limit batch;
$$;

create index receipts_image_path_idx on public.receipts (image_path) where image_path is not null;
