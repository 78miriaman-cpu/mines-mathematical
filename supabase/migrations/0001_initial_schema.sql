-- Mines Mathematical: secure backend foundation
-- Apply in Supabase SQL Editor. This schema stores server-side DEMO credits only.
-- Do not use it for real-money deposits or withdrawals until payment verification,
-- admin access, legal/compliance review, and production security testing are complete.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  role text not null default 'user' check (role in ('user','admin')),
  created_at timestamptz not null default now()
);

create table if not exists public.wallets (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  balance numeric(18,2) not null default 0 check (balance >= 0),
  currency text not null default 'USD',
  updated_at timestamptz not null default now()
);

create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  type text not null check (type in ('demo_credit','stake','payout','withdrawal','refund','adjustment')),
  amount numeric(18,2) not null check (amount > 0),
  status text not null default 'completed' check (status in ('pending','completed','rejected','reversed')),
  reference text unique,
  description text,
  created_at timestamptz not null default now()
);

create table if not exists public.deposit_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  amount numeric(18,2) not null check (amount > 0),
  reference text not null unique,
  method text not null default 'demo',
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id)
);

create table if not exists public.withdrawal_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  amount numeric(18,2) not null check (amount > 0),
  payout_details text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id)
);

-- Create a profile and zero-balance wallet whenever a user signs up.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, email) values (new.id, new.email)
  on conflict (id) do nothing;
  insert into public.wallets (user_id) values (new.id)
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_mines on auth.users;
create trigger on_auth_user_created_mines
after insert on auth.users
for each row execute function public.handle_new_user();

-- RLS: users can read their own records; no client can directly change balances.
alter table public.profiles enable row level security;
alter table public.wallets enable row level security;
alter table public.transactions enable row level security;
alter table public.deposit_requests enable row level security;
alter table public.withdrawal_requests enable row level security;

drop policy if exists "read own profile" on public.profiles;
create policy "read own profile" on public.profiles for select to authenticated using (id = (select auth.uid()));

drop policy if exists "read own wallet" on public.wallets;
create policy "read own wallet" on public.wallets for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists "read own transactions" on public.transactions;
create policy "read own transactions" on public.transactions for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists "read own deposits" on public.deposit_requests;
create policy "read own deposits" on public.deposit_requests for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists "create own deposit requests" on public.deposit_requests;
create policy "create own deposit requests" on public.deposit_requests for insert to authenticated with check (user_id = (select auth.uid()) and status = 'pending');

drop policy if exists "read own withdrawals" on public.withdrawal_requests;
create policy "read own withdrawals" on public.withdrawal_requests for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists "create own withdrawal requests" on public.withdrawal_requests;
create policy "create own withdrawal requests" on public.withdrawal_requests for insert to authenticated with check (user_id = (select auth.uid()) and status = 'pending');

-- Admin approval is server-side and atomic. Only profiles with role='admin' may call.
create or replace function public.admin_review_demo_deposit(p_request_id uuid, p_approve boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.deposit_requests%rowtype;
begin
  if not exists (select 1 from public.profiles where id = (select auth.uid()) and role = 'admin') then
    raise exception 'Admin access required';
  end if;

  select * into r from public.deposit_requests where id = p_request_id for update;
  if not found or r.status <> 'pending' then
    raise exception 'Request not found or already reviewed';
  end if;

  update public.deposit_requests
    set status = case when p_approve then 'approved' else 'rejected' end,
        reviewed_at = now(), reviewed_by = (select auth.uid())
    where id = p_request_id;

  if p_approve then
    update public.wallets set balance = balance + r.amount, updated_at = now()
      where user_id = r.user_id;
    insert into public.transactions(user_id,type,amount,status,reference,description)
      values (r.user_id,'demo_credit',r.amount,'completed','deposit:' || r.id::text,'Admin-approved demo credit; not a verified payment');
  end if;
end;
$$;

revoke all on function public.admin_review_demo_deposit(uuid, boolean) from public;
grant execute on function public.admin_review_demo_deposit(uuid, boolean) to authenticated;

-- Prevent users from changing role, wallet balances, ledger entries, or review outcomes
-- through the public client: no insert/update/delete policies are intentionally provided
-- for profiles, wallets, or transactions, and no update policies for request tables.

grant select on public.profiles, public.wallets, public.transactions,
  public.deposit_requests, public.withdrawal_requests to authenticated;
grant insert on public.deposit_requests, public.withdrawal_requests to authenticated;
