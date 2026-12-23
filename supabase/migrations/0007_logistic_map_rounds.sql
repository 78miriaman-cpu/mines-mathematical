-- Apply after 0005 and 0006. New demo rounds use the guest logistic-map algorithm.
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
 s double precision;
 g double precision;
 x double precision;
 seq double precision[] := array[]::double precision[];
 i int;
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
 -- Match the guest board: iterate the logistic map, then choose the
 -- lowest values, breaking ties by original tile index.
 x := s;
 for i in 0..24 loop
   x := g*x*(1-x);
   seq := array_append(seq,x);
 end loop;
 select array_agg(pos order by val,pos) into positions
 from (
   select j-1 as pos, seq[j] as val
   from generate_series(1,25) j
   order by seq[j],j
   limit p_mine_count
 ) ranked;
 update public.wallets set balance=balance-p_bet,updated_at=now() where user_id=uid;
 insert into public.transactions(user_id,type,amount,status,reference,description)
 values(uid,'stake',p_bet,'completed','mines-stake:'||gen_random_uuid()::text,'Mines demo round stake');
 insert into public.mines_rounds(user_id,bet,mine_count,mine_positions,seed,growth)
 values(uid,p_bet,p_mine_count,positions,s,g) returning id into rid;
 return jsonb_build_object('roundId',rid,'seed',s,'growth',g,'balance',bal-p_bet);
end;
$$;
