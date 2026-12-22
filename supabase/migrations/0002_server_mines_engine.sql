-- Server-authoritative Mines game. Demo credits only; not for real-money gambling.
create table if not exists public.mines_rounds (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 bet numeric(18,2) not null check (bet >= 10),
 mine_count int not null check (mine_count in (5,7,10,15,20,24)),
 mine_positions int[] not null,
 revealed_positions int[] not null default '{}',
 status text not null default 'active' check (status in ('active','lost','cashed_out')),
 seed numeric not null,
 growth numeric not null,
 payout numeric(18,2) not null default 0,
 created_at timestamptz not null default now(),
 finished_at timestamptz
);
create index if not exists mines_rounds_user_active_idx on public.mines_rounds(user_id,status);
alter table public.mines_rounds enable row level security;
drop policy if exists "read own mines rounds" on public.mines_rounds;
create policy "read own mines rounds" on public.mines_rounds for select to authenticated using(user_id=(select auth.uid()));
grant select on public.mines_rounds to authenticated;

create or replace function public.mines_start_round(p_bet numeric,p_mine_count int)
returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid := auth.uid(); bal numeric; rid uuid; s numeric; g numeric; positions int[];
begin
 if uid is null then raise exception 'Authentication required'; end if;
 if p_bet is null or p_bet < 10 or p_bet > 1000000 or p_bet <> round(p_bet,2) then raise exception 'Invalid bet'; end if;
 if p_mine_count not in (5,7,10,15,20,24) then raise exception 'Invalid mine count'; end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,0));
 if exists(select 1 from public.mines_rounds where user_id=uid and status='active') then raise exception 'You already have an active round'; end if;
 select balance into bal from public.wallets where user_id=uid for update;
 if bal is null or bal < p_bet then raise exception 'Insufficient wallet balance'; end if;
 s := (('x' || encode(gen_random_bytes(4),'hex'))::bit(32)::bigint)::numeric / 4294967296;
 if s=0 then s:=0.00000001; end if;
 g := 3.57 + ((('x' || encode(gen_random_bytes(4),'hex'))::bit(32)::bigint)::numeric / 4294967296)*0.43;
 select array_agg(pos order by rnd) into positions from (select i as pos, gen_random_uuid() as rnd from generate_series(0,24) i) q limit p_mine_count;
 -- Select exactly p_mine_count unique positions using random ordering.
 select array_agg(pos) into positions from (select i as pos from generate_series(0,24) i order by gen_random_bytes(16) limit p_mine_count) q;
 update public.wallets set balance=balance-p_bet,updated_at=now() where user_id=uid;
 insert into public.transactions(user_id,type,amount,status,reference,description)
 values(uid,'stake',p_bet,'completed','mines-stake:'||gen_random_uuid()::text,'Mines demo round stake');
 insert into public.mines_rounds(user_id,bet,mine_count,mine_positions,seed,growth)
 values(uid,p_bet,p_mine_count,positions,s,g) returning id into rid;
 return jsonb_build_object('roundId',rid,'seed',s,'growth',g,'balance',bal-p_bet);
end; $$;

create or replace function public.mines_reveal_tile(p_round_id uuid,p_position int)
returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); r public.mines_rounds%rowtype; n int; mult numeric:=1; payout numeric;
begin
 if uid is null then raise exception 'Authentication required'; end if;
 if p_position<0 or p_position>24 then raise exception 'Invalid tile'; end if;
 select * into r from public.mines_rounds where id=p_round_id and user_id=uid for update;
 if not found or r.status<>'active' then raise exception 'Round is not active'; end if;
 if p_position=any(r.revealed_positions) then raise exception 'Tile already revealed'; end if;
 if p_position=any(r.mine_positions) then
  update public.mines_rounds set revealed_positions=array_append(revealed_positions,p_position),status='lost',finished_at=now() where id=r.id;
  return jsonb_build_object('mine',true,'revealed',r.revealed_positions||p_position,'status','lost');
 end if;
 update public.mines_rounds set revealed_positions=array_append(revealed_positions,p_position) where id=r.id;
 n:=cardinality(r.revealed_positions)+1;
 for i in 0..n-1 loop mult:=mult*(25-i)::numeric/(25-r.mine_count-i)::numeric; end loop;
 payout:=round(r.bet*mult*0.97,2);
 return jsonb_build_object('mine',false,'revealed',r.revealed_positions||p_position,'safeCount',n,'multiplier',mult*0.97,'payout',payout);
end; $$;

create or replace function public.mines_cashout(p_round_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); r public.mines_rounds%rowtype; n int; mult numeric:=1; amount numeric; bal numeric;
begin
 if uid is null then raise exception 'Authentication required'; end if;
 select * into r from public.mines_rounds where id=p_round_id and user_id=uid for update;
 if not found or r.status<>'active' then raise exception 'Round is not active'; end if;
 n:=cardinality(r.revealed_positions);
 if n=0 then raise exception 'Reveal at least one gem before cashing out'; end if;
 for i in 0..n-1 loop mult:=mult*(25-i)::numeric/(25-r.mine_count-i)::numeric; end loop;
 amount:=round(r.bet*mult*0.97,2);
 update public.wallets set balance=balance+amount,updated_at=now() where user_id=uid returning balance into bal;
 update public.mines_rounds set status='cashed_out',payout=amount,finished_at=now() where id=r.id;
 insert into public.transactions(user_id,type,amount,status,reference,description)
 values(uid,'payout',amount,'completed','mines-payout:'||r.id::text,'Mines demo round cash-out');
 return jsonb_build_object('payout',amount,'balance',bal,'status','cashed_out');
end; $$;
revoke all on function public.mines_start_round(numeric,int) from public,anon;
revoke all on function public.mines_reveal_tile(uuid,int) from public,anon;
revoke all on function public.mines_cashout(uuid) from public,anon;
grant execute on function public.mines_start_round(numeric,int) to authenticated;
grant execute on function public.mines_reveal_tile(uuid,int) to authenticated;
grant execute on function public.mines_cashout(uuid) to authenticated;
