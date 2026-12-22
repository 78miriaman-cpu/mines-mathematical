create table if not exists public.promo_redemptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  code text not null,
  amount numeric(12,2) not null default 50,
  created_at timestamptz not null default now(),
  unique(user_id, code)
);
alter table public.promo_redemptions enable row level security;
drop policy if exists "Users can read own promo redemptions" on public.promo_redemptions;
create policy "Users can read own promo redemptions" on public.promo_redemptions
 for select to authenticated using (auth.uid() = user_id);

create or replace function public.redeem_demo_promo(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_code text := upper(trim(coalesce(p_code,'')));
  v_balance numeric(12,2);
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  if v_code not in ('BIFKNGDG','BUGGUHF','HIGVHFJB') then
    raise exception 'Invalid promo code';
  end if;
  insert into public.promo_redemptions(user_id,code,amount)
  values(v_user,v_code,50);
  update public.wallets set balance=balance+50, updated_at=now()
    where user_id=v_user returning balance into v_balance;
  if not found then raise exception 'Account wallet not found'; end if;
  insert into public.transactions(user_id,type,amount,status,description)
  values(v_user,'promo',50,'completed','Demo promo code: '||v_code);
  return jsonb_build_object('success',true,'credited',50,'balance',v_balance);
exception when unique_violation then
  raise exception 'This promo code has already been redeemed on this account';
end;
$$;
revoke all on function public.redeem_demo_promo(text) from public, anon;
grant execute on function public.redeem_demo_promo(text) to authenticated;
