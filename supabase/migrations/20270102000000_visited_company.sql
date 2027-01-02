-- Each receipt now says which company the claimant went to see. On the claim form this is the
-- "Company" column. The app asks for it on every new receipt; receipts saved before this have
-- it empty, and the form then falls back to the company that issued the receipt.
alter table public.receipts
    add column visited_company text not null default '' check (char_length(visited_company) <= 200);

-- The company that issued the receipt (the shop or restaurant) is optional now.
alter table public.receipts drop constraint receipts_company_check;
alter table public.receipts add constraint receipts_company_check check (char_length(company) <= 200);

-- save_receipt stores the visited company too. An older build of the app doesn't send one, and
-- when it edits a receipt the visited company already saved is left alone.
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
        insert into public.receipts
            (expense_date, nature_of_expense, company, visited_company, names, amount, image_path, description)
        values
            (r.expense_date, r.nature_of_expense, coalesce(r.company, ''), coalesce(r.visited_company, ''),
             r.names, r.amount, r.image_path, coalesce(r.description, ''))
        returning id into v_id;
    else
        update public.receipts set
            expense_date      = r.expense_date,
            nature_of_expense = r.nature_of_expense,
            company           = coalesce(r.company, ''),
            visited_company   = case
                                    when jsonb_exists(p_receipt, 'visited_company') then coalesce(r.visited_company, '')
                                    else visited_company
                                end,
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
