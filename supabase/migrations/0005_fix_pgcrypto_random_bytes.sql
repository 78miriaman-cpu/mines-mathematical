-- Fix gen_random_bytes lookup when pgcrypto is installed in extensions.
-- Apply after migration 0002; replaces only the round-start function.
create or replace function public.mines_start_round(p_bet numeric,p_mine_count int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_catalog
as $$
declare
 uid uuid := auth.uid();
 bal numeric;
 rid uuid;
 s numeric;
 g numeric;
 positions int[];
begin
 if uid is null then raise exception 'Authentication required'; end if;
 if p_bet is null or p_bet < 10 or p_bet > 1000000 or p_bet <> round(p_bet,2) then raise exception 'Invalid bet'; end if;
 if p_mine_count not in (5,7,10,15,20,24) then raise exception 'Invalid mine count'; end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,0));
 if exists(select 1 from public.mines_rounds where user_id=uid and status='active') then raise exception 'You already have an active round'; end if;
 select balance into bal from public.wallets where user_id=uid for update;
 if bal is null or bal < p_bet then raise exception 'Insufficient wallet balance'; end if;
 s := (('x' || encode(extensions.gen_random_bytes(4),'hex'))::bit(32)::bigint)::numeric / 4294967296;
 if s=0 then s:=0.00000001; end if;
 g := 3.57 + ((('x' || encode(extensions.gen_random_bytes(4),'hex'))::bit(32)::bigint)::numeric / 4294967296)*0.43;
 select array_agg(pos) into positions
 from (select i as pos from generate_series(0,24) i order by extensions.gen_random_bytes(16) limit p_mine_count) q;
 update public.wallets set balance=balance-p_bet,updated_at=now() where user_id=uid;
 insert into public.transactions(user_id,type,amount,status,reference,description)
 values(uid,'stake',p_bet,'completed','mines-stake:'||gen_random_uuid()::text,'Mines demo round stake');
 insert into public.mines_rounds(user_id,bet,mine_count,mine_positions,seed,growth)
 values(uid,p_bet,p_mine_count,positions,s,g) returning id into rid;
 return jsonb_build_object('roundId',rid,'seed',s,'growth',g,'balance',bal-p_bet);
end;
$$;
