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
  mult := mult*0.97;
 end if;
 select balance into bal from public.wallets where user_id=uid;
 return jsonb_build_object('round',jsonb_build_object(
  'roundId',r.id,'bet',r.bet,'mines',r.mine_count,
  'revealed',r.revealed_positions,'safeCount',n,'multiplier',mult,
  'seed',r.seed,'growth',r.growth),'balance',bal);
end; $$;
revoke all on function public.mines_resume_round() from public,anon;
grant execute on function public.mines_resume_round() to authenticated;
