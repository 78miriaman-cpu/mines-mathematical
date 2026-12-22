-- Telegram-reviewed demo deposits. Only server-side Telegram webhook can call the review RPC.
create or replace function public.admin_review_demo_deposit_from_telegram(
  p_request_id uuid,
  p_approve boolean,
  p_admin_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.deposit_requests%rowtype;
  new_balance numeric(18,2);
begin
  if not exists (
    select 1 from public.profiles
    where id = p_admin_id and role = 'admin'
  ) then
    raise exception 'Telegram reviewer is not an authorized admin';
  end if;

  select * into r
  from public.deposit_requests
  where id = p_request_id
  for update;

  if not found or r.status <> 'pending' then
    raise exception 'Request not found or already reviewed';
  end if;

  update public.deposit_requests
  set status = case when p_approve then 'approved' else 'rejected' end,
      reviewed_at = now(),
      reviewed_by = p_admin_id
  where id = p_request_id;

  if p_approve then
    update public.wallets
    set balance = balance + r.amount, updated_at = now()
    where user_id = r.user_id
    returning balance into new_balance;

    if not found then raise exception 'User wallet not found'; end if;

    insert into public.transactions(user_id,type,amount,status,reference,description)
    values (r.user_id,'demo_credit',r.amount,'completed',
      'telegram-deposit:' || r.id::text,
      'Telegram-admin-approved DEMO deposit; no real payment verified');
  end if;

  return jsonb_build_object(
    'request_id', r.id,
    'status', case when p_approve then 'approved' else 'rejected' end,
    'amount', r.amount,
    'balance', new_balance
  );
end;
$$;

revoke all on function public.admin_review_demo_deposit_from_telegram(uuid,boolean,uuid) from public, anon, authenticated;
grant execute on function public.admin_review_demo_deposit_from_telegram(uuid,boolean,uuid) to service_role;
