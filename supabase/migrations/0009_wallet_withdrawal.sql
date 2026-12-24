-- Simulated wallet withdrawals: reserve funds when a request is submitted.
create or replace function public.request_wallet_withdrawal(p_amount numeric, p_details text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u uuid := auth.uid();
  rid uuid := gen_random_uuid();
  b numeric(18,2);
begin
  if u is null then raise exception 'Sign in required'; end if;
  if p_amount is null or p_amount <= 0 or p_amount > 1000000 or p_amount <> round(p_amount,2)
     or p_details is null or length(trim(p_details)) = 0 or length(p_details)>500 then
    raise exception 'Invalid withdrawal details';
  end if;
  update public.wallets set balance = balance - p_amount, updated_at = now()
  where user_id = u and balance >= p_amount returning balance into b;
  if not found then raise exception 'Insufficient balance or wallet not found'; end if;
  insert into public.withdrawal_requests(id,user_id,amount,payout_details,status)
  values(rid,u,p_amount,p_details,'pending');
  insert into public.transactions(user_id,type,amount,status,reference,description)
  values(u,'withdrawal',p_amount,'pending','withdrawal:'||rid::text,'Simulated withdrawal request');
  return jsonb_build_object('request_id',rid,'balance',b,'status','pending');
end;
$$;
revoke all on function public.request_wallet_withdrawal(numeric,text) from public, anon;
grant execute on function public.request_wallet_withdrawal(numeric,text) to authenticated;
-- Admin review: rejection restores the reserved amount exactly once.
create or replace function public.review_wallet_withdrawal(p_request_id uuid, p_approve boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u uuid := auth.uid();
  r public.withdrawal_requests%rowtype;
begin
  if u is null or not exists(select 1 from public.profiles where id=u and role='admin') then
    raise exception 'Admin access required';
  end if;
  if p_approve is null then raise exception 'Decision required'; end if;
  select * into r from public.withdrawal_requests where id=p_request_id for update;
  if not found or r.status <> 'pending' then raise exception 'Request not pending'; end if;
  update public.withdrawal_requests set status=case when p_approve then 'approved' else 'rejected' end,
    reviewed_at=now(), reviewed_by=u where id=r.id;
  update public.transactions set status=case when p_approve then 'completed' else 'rejected' end
    where reference='withdrawal:'||r.id::text;
  if not p_approve then
    update public.wallets set balance=balance+r.amount, updated_at=now() where user_id=r.user_id;
    if not found then raise exception 'Wallet not found'; end if;
    insert into public.transactions(user_id,type,amount,status,reference,description)
    values(r.user_id,'refund',r.amount,'completed','withdrawal-refund:'||r.id::text,'Withdrawal rejected');
  end if;
  return jsonb_build_object('request_id',r.id,'status',case when p_approve then 'approved' else 'rejected' end);
end;
$$;
revoke all on function public.review_wallet_withdrawal(uuid,boolean) from public, anon;
grant execute on function public.review_wallet_withdrawal(uuid,boolean) to authenticated;
