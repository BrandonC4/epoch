-- Models an automated player to check pacing. Rolls back; run with:
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f tool/pacing.sql
-- The player checks in every 2 minutes in the first hour, then 6 times a day, acting on whatever is
-- affordable that most relieves its current constraint or era requirement.
begin;
do $$
declare
  u uuid := gen_random_uuid(); c uuid; t0 timestamptz; t timestamptz; s jsonb; pick text; o record; v_seen text := 'foundation'; v_era text; visits int := 0; acts int := 0;
  hours numeric; i int; first_day_acts int := 0;
begin
  insert into auth.users (id, instance_id, aud, role, email) values (u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pacing@example.test');
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  perform public.register_identity('pacing_player', 'Pacing'); perform public.survey_planet(); perform public.found_civilization('Pacing model', '', 0, 0, 0);
  select id into c from public.civilizations where founder_id = u;
  select reconciled_at into t0 from public.civilization_state where civilization_id = c;
  t := t0;
  for i in 1..(select 90 + 6 * 30) loop
    t := t + case when i <= 20 then interval '30 seconds' when i <= 45 then interval '2 minutes' when i <= 90 then interval '6 minutes' else interval '4 hours' end;
    visits := visits + 1;
    for j in 1..4 loop
      perform sim.reconcile(c, t);
      s := sim.snapshot(c, u, t);
      begin perform sim.advance_era(c, t); exception when others then null; end;
      select era into v_era from public.civilizations where id = c;
      if v_era <> v_seen then
        raise notice '% entered after % h, % visits, % actions', v_era, round(extract(epoch from t - t0) / 3600, 1), visits, acts; v_seen := v_era; end if;
      -- research
      for o in select x->>'key' k from jsonb_array_elements(s->'technologies') x where x->>'state' = 'available' order by (x->>'key' in ('metallurgy','signal_theory','seismic_survey','process_automation')) desc, (x->'cost'->>'research')::numeric loop
        begin perform sim.start_research(c, o.k, t); acts := acts + 1; exit; exception when others then null; end;
      end loop;
      -- construction: constraints first, then the lowest level facility
      for o in select f->>'key' k from jsonb_array_elements(s->'facilities') f
        where f->>'locked_by' is null and not (f->>'at_era_limit')::boolean
        order by exists (select 1 from jsonb_array_elements(s->'constraints') q where q->>'facility' = f->>'key' and q->>'kind' <> 'storage') desc,
          case when (f->>'next_power')::numeric - (f->>'power')::numeric + (s->'power'->>'demand')::numeric > (s->'power'->>'supply')::numeric and f->>'key' <> 'solar_array' then 1 else 0 end,
          (f->>'level')::int, (f->>'seconds')::int loop
        begin perform sim.start_construction(c, o.k, t); acts := acts + 1; exit; exception when others then null; end;
      end loop;
    end loop;
    if i in (20, 45, 90, 96, 120, 150, 180, 210, 240, 270) then
      raise notice 'h=% acts=% pop=% eff=% levels=% stocks=% constraints=%', round(extract(epoch from t - t0) / 3600, 1), acts, s->'population'->>'current', s->>'efficiency',
        (select string_agg(left(facility, 5) || level, ' ' order by facility) from public.civilization_facilities where civilization_id = c),
        (select string_agg(left(resource, 4) || ':' || round(amount), ' ' order by resource) from public.civilization_stocks where civilization_id = c),
        (select string_agg(q->>'kind', ',') from jsonb_array_elements(s->'constraints') q);
    end if;
  end loop;
end $$;
rollback;
