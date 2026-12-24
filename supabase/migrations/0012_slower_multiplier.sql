-- Gradual multiplier growth for demo rounds, consistent across reveal, cashout and resume.
-- Return the full board only after a round ends.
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
  return jsonb_build_object('mine',true,'revealed',r.revealed_positions||p_position,'status','lost','minePositions',r.mine_positions);
 end if;
 update public.mines_rounds set revealed_positions=array_append(revealed_positions,p_position) where id=r.id;
 n:=cardinality(r.revealed_positions)+1;
 for i in 0..n-1 loop mult:=mult*(25-i)::numeric/(25-r.mine_count-i)::numeric; end loop;
 mult:=greatest(1.01,least(power(mult,0.4)*0.97,100));
 payout:=round(r.bet*mult,2);
 return jsonb_build_object('mine',false,'revealed',r.revealed_positions||p_position,'safeCount',n,'multiplier',mult,'payout',payout);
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
 amount:=round(r.bet*greatest(1.01,least(power(mult,0.4)*0.97,100)),2);
 update public.wallets set balance=balance+amount,updated_at=now() where user_id=uid returning balance into bal;
 update public.mines_rounds set status='cashed_out',payout=amount,finished_at=now() where id=r.id;
 insert into public.transactions(user_id,type,amount,status,reference,description)
 values(uid,'payout',amount,'completed','mines-payout:'||r.id::text,'Mines demo round cash-out');
 return jsonb_build_object('payout',amount,'balance',bal,'status','cashed_out','minePositions',r.mine_positions);
end; $$;


-- Restore a user's unfinished demo round without exposing mine positions.
create or replace function public.mines_resume_round()
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 uid uuid := auth.uid();
 r public.mines_rounds%rowtype;
 n int;
 mult numeric := 1;
 bal numeric;
begin
 if uid is null then raise exception 'Authentication required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,0));
 select * into r from public.mines_rounds
 where user_id=uid and status='active'
 order by created_at desc limit 1 for update;
 if not found then return jsonb_build_object('round',null); end if;
 n := cardinality(r.revealed_positions);
 if n > 0 then
  for i in 0..n-1 loop
   mult := mult*(25-i)::numeric/(25-r.mine_count-i)::numeric;
  end loop;
  mult := greatest(1.01,least(power(mult,0.4)*0.97,100));
 end if;
 select balance into bal from public.wallets where user_id=uid;
 return jsonb_build_object('round',jsonb_build_object(
  'roundId',r.id,'bet',r.bet,'mines',r.mine_count,
  'revealed',r.revealed_positions,'safeCount',n,'multiplier',mult,
  'seed',r.seed,'growth',r.growth),'balance',bal);
end; $$;

revoke all on function public.mines_reveal_tile(uuid,int), public.mines_cashout(uuid), public.mines_resume_round() from public,anon;
grant execute on function public.mines_reveal_tile(uuid,int), public.mines_cashout(uuid), public.mines_resume_round() to authenticated;
