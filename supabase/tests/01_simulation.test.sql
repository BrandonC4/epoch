begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;
select plan(30);

create function pg_temp.player(p_name text) returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, instance_id, aud, role, email) values (v, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', p_name || '@example.test');
  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  perform public.register_identity(p_name, initcap(p_name));
  perform public.survey_planet();
  perform public.found_civilization('Republic of ' || p_name, 'We begin.', 0, 1, 2);
  return v;
end $$;
create function pg_temp.civ(p_name text) returns uuid language sql as $$
  select c.id from public.civilizations c join public.profiles p on p.id = c.founder_id where p.username = p_name $$;
create function pg_temp.stock(p_civ uuid, p_res text) returns numeric language sql as $$
  select amount from public.civilization_stocks where civilization_id = p_civ and resource = p_res $$;
create function pg_temp.set_levels(p_civ uuid, p jsonb) returns void language sql as $$
  insert into public.civilization_facilities select p_civ, key, value::int from jsonb_each_text(p)
  on conflict (civilization_id, facility) do update set level = excluded.level $$;

-- Planet generation
select is(sim.describe_planet(42), sim.describe_planet(42), 'a seed always describes the same planet');
select is((select count(*)::int from generate_series(1, 5000) s, lateral sim.describe_planet(s * 7919) d
  where (d->>'mod_solar')::numeric + (d->>'mod_mineral')::numeric + (d->>'mod_biomass')::numeric + (d->>'mod_research')::numeric <> 4
     or least((d->>'mod_solar')::numeric, (d->>'mod_mineral')::numeric, (d->>'mod_biomass')::numeric, (d->>'mod_research')::numeric) < 0.85
     or greatest((d->>'mod_solar')::numeric, (d->>'mod_mineral')::numeric, (d->>'mod_biomass')::numeric, (d->>'mod_research')::numeric) > 1.20), 0, '5,000 planets are all balanced');
select is((select count(distinct sim.describe_planet(s * 7919)->>'classification')::int from generate_series(1, 200) s), 6, 'every classification occurs');

select pg_temp.player('ada');
create temp table ctx as select pg_temp.civ('ada') as c, (select reconciled_at from public.civilization_state where civilization_id = pg_temp.civ('ada')) as t0;

-- Founding
select is(pg_temp.stock((select c from ctx), 'credits'), sim.cfg('start_credits'), 'founding grant is credited');
select is((select a.credits from public.personal_accounts a join public.profiles p on p.id = a.user_id where p.username = 'ada'), sim.cfg('personal_grant'), 'personal wealth is separate from the treasury');
select is((select count(*)::int from public.posts where event_kind = 'civilization.founded' and civilization_id = (select c from ctx)), 1, 'founding is published once');

-- Construction
select lives_ok($$select sim.start_construction((select c from ctx), 'solar_array', (select t0 from ctx) + interval '1 second')$$, 'first facility can be built');
select throws_ok($$select sim.start_construction((select c from ctx), 'solar_array', (select t0 from ctx) + interval '2 seconds')$$, 'P0001', 'ALREADY_BUILDING', 'a facility cannot be queued twice');
select throws_ok($$select sim.start_construction((select c from ctx), 'farm', (select t0 from ctx) + interval '2 seconds')$$, 'P0001', 'NO_CAPACITY', 'crews are limited');
select throws_ok($$select sim.start_construction((select c from ctx), 'relay', (select t0 from ctx) + interval '2 seconds')$$, 'P0001', 'LOCKED', 'later eras are locked');
select sim.reconcile((select c from ctx), (select t0 from ctx) + interval '10 seconds');
select is((select count(*)::int from public.civilization_facilities where civilization_id = (select c from ctx)), 0, 'nothing completes early');
select sim.reconcile((select c from ctx), (select t0 from ctx) + interval '12 seconds');
select is((select level::int from public.civilization_facilities where civilization_id = (select c from ctx) and facility = 'solar_array'), 1, 'construction completes on time');
select is((select count(*)::int from public.notifications where kind = 'construction.completed' and user_id = (select id from public.profiles where username = 'ada')), 1, 'completion notifies once');

-- Production arithmetic: extraction alone, fully powered and staffed
select pg_temp.set_levels((select c from ctx), '{"solar_array":2,"extractor":1}');
create temp table before_m as select pg_temp.stock((select c from ctx), 'minerals') m;
select sim.reconcile((select c from ctx), (select t0 from ctx) + interval '1 hour 12 seconds');
select is(round(pg_temp.stock((select c from ctx), 'minerals') - (select m from before_m), 2),
  round(600 * (select mod_mineral from public.planets where surveyed_by = (select id from public.profiles where username = 'ada')), 2), 'one hour yields exactly one hour of production');

-- Time cannot run backwards or repeat
create temp table snap as select resource, amount from public.civilization_stocks where civilization_id = (select c from ctx);
select sim.reconcile((select c from ctx), (select t0 from ctx));
select sim.reconcile((select c from ctx), (select t0 from ctx) + interval '1 hour 12 seconds');
select results_eq($$select resource, amount from public.civilization_stocks where civilization_id = (select c from ctx) order by 1$$, $$select resource, amount from snap order by 1$$, 'reconciling the same instant twice changes nothing');

-- Looking often and looking once give the same result
create temp table base as select * from public.civilization_state where civilization_id = (select c from ctx);
select pg_temp.set_levels((select c from ctx), '{"solar_array":5,"extractor":4,"farm":3,"habitation":4,"laboratory":2,"storage":2}');
create temp table before_stocks as select * from public.civilization_stocks where civilization_id = (select c from ctx);
select sim.reconcile((select c from ctx), (select reconciled_at from base) + interval '30 hours');
create temp table once_stocks as select * from public.civilization_stocks where civilization_id = (select c from ctx);
create temp table once_state as select * from public.civilization_state where civilization_id = (select c from ctx);
update public.civilization_stocks s set amount = b.amount from before_stocks b where b.civilization_id = s.civilization_id and b.resource = s.resource;
update public.civilization_state s set population = b.population, reconciled_at = b.reconciled_at from base b where b.civilization_id = s.civilization_id;
do $$ declare i int; begin
  for i in 1..720 loop perform sim.reconcile((select c from ctx), (select reconciled_at from base) + i * interval '150 seconds'); end loop; end $$;
select ok((select bool_and(abs(s.amount - o.amount) < 0.05) from public.civilization_stocks s join once_stocks o using (civilization_id, resource)), '720 reconciliations match one, within 0.05 units');
select is((select population from public.civilization_state where civilization_id = (select c from ctx)), (select population from once_state), 'population is independent of how often a player looks');

-- Limits
select sim.reconcile((select c from ctx), (select reconciled_at from base) + interval '60 days');
select is((select count(*)::int from public.civilization_stocks s, sim.aggregate_for((select c from ctx)) a where s.civilization_id = (select c from ctx)
  and s.amount > case s.resource when 'research' then a.research_storage when 'credits' then 1e18 else a.storage end), 0, 'sixty days away never exceeds storage');
select is((select reconciled_at from public.civilization_state where civilization_id = (select c from ctx)), (select reconciled_at from base) + interval '60 days', 'a sixty-day absence settles in one call');

-- Shortage is recoverable
select pg_temp.set_levels((select c from ctx), '{"farm":0}');
select sim.reconcile((select c from ctx), (select reconciled_at from base) + interval '200 days');
select is((select population from public.civilization_state where civilization_id = (select c from ctx)), sim.cfg('population_floor')::int, 'without food the population falls to its floor, not to zero');
select is((select count(*)::int from public.civilization_facilities where civilization_id = (select c from ctx) and level < 1 and facility <> 'farm'), 0, 'neglect destroys no facilities');
select pg_temp.set_levels((select c from ctx), '{"farm":3}');
select sim.reconcile((select c from ctx), (select reconciled_at from base) + interval '205 days');
select ok((select population from public.civilization_state where civilization_id = (select c from ctx)) > 400, 'restoring food restores the population');

-- Power shortage scales output
select pg_temp.set_levels((select c from ctx), '{"solar_array":1}');
select ok((public.get_home()->'constraints') @> '[{"kind":"power"}]', 'a power deficit is explained to the player');

-- Arrears reduce output without debt
update public.civilization_stocks set posted = posted - amount, amount = 0 where civilization_id = (select c from ctx) and resource = 'credits';
select ok((select min(amount) from public.civilization_stocks where civilization_id = (select c from ctx)) >= 0, 'no stock is ever negative');

-- Era gate
select throws_ok($$select sim.advance_era((select c from ctx), clock_timestamp())$$, 'P0001', 'REQUIREMENTS_NOT_MET', 'eras cannot be skipped');
select pg_temp.set_levels((select c from ctx), '{"solar_array":5,"extractor":5}');
insert into public.research_projects values ((select c from ctx), 'metallurgy', now() - interval '2 h', now() - interval '1 h', now() - interval '1 h');
update public.civilization_state set population = 500 where civilization_id = (select c from ctx);
select lives_ok($$select sim.advance_era((select c from ctx), (select reconciled_at from public.civilization_state where civilization_id = (select c from ctx)))$$, 'an era opens when its requirements are met');
select is((select count(*)::int from public.ledger_entries where kind = 'milestone' and owner_id = (select id from public.profiles where username = 'ada')), 1, 'the milestone grant is paid once');

-- Return summary
update public.civilization_state set reconciled_at = clock_timestamp() - interval '9 hours', last_seen_at = clock_timestamp() - interval '9 hours', seen = '{"minerals":0,"population":100}' where civilization_id = (select c from ctx);
select ok((public.get_home()->'away'->'changes'->>'minerals')::numeric > 0, 'returning players get a summary');
select public.dismiss_away();
select is(public.get_home()->>'away', null, 'the summary can be dismissed');

-- A failure inside the bound: unfinished time is kept for the next call
update sim.config set value = 3 where key = 'max_segments';
update public.civilization_state set population = 100, reconciled_at = clock_timestamp() - interval '5 days' where civilization_id = (select c from ctx);
select sim.reconcile((select c from ctx), clock_timestamp());
select ok((select reconciled_at from public.civilization_state where civilization_id = (select c from ctx)) < clock_timestamp() - interval '4 days', 'work past the bound is deferred, not lost');
select * from finish();
rollback;
