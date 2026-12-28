-- The simulation engine. See docs/SIMULATION.md.

-- ---------------------------------------------------------------------------
-- Cost and output curves
-- ---------------------------------------------------------------------------
create type sim.cost as (minerals numeric, biomass numeric, alloys numeric, credits numeric, research numeric, seconds integer);

create function sim.output_at(t public.facility_types, p_level int) returns numeric
language sql immutable set search_path = '' as $$
  select t.output_base * p_level * (1 + t.output_curve * greatest(p_level - 1, 0))
$$;

create function sim.modifier(p_civ uuid, p_target text) returns numeric
language sql stable set search_path = '' as $$
  select 1 + coalesce(sum((e->>'add')::numeric), 0)
  from public.research_projects r
  join public.technologies t on t.key = r.technology
  cross join lateral jsonb_array_elements(t.effects) e
  where r.civilization_id = p_civ and r.completed_at is not null and e->>'target' = p_target
$$;

create function sim.facility_cost(p_civ uuid, t public.facility_types, p_level int) returns sim.cost
language sql stable set search_path = '' as $$
  select row(
    ceil(t.cost_minerals * power(t.cost_growth, p_level - 1)),
    ceil(t.cost_biomass * power(t.cost_growth, p_level - 1)),
    case when p_level >= t.alloys_from_level
      then ceil(t.cost_alloys * power(t.cost_growth, p_level - t.alloys_from_level)) else 0 end,
    ceil(t.cost_credits * power(t.cost_growth, p_level - 1)),
    0::numeric,
    greatest(5, ceil(t.duration_s * power(t.duration_growth, p_level - 1) * sim.modifier(p_civ, 'build_time')))::int
  )::sim.cost
$$;

create function sim.construction_slots(p_civ uuid) returns int
language sql stable set search_path = '' as $$
  select (sim.cfg('construction_slots') + sim.modifier(p_civ, 'slots') - 1)::int
$$;

-- ---------------------------------------------------------------------------
-- Aggregate: everything about a civilization that is constant between orders
-- ---------------------------------------------------------------------------
create type sim.aggregate as (
  supply numeric, demand numeric, jobs numeric, upkeep numeric, housing numeric,
  minerals numeric, biomass numeric, alloys numeric, alloy_input numeric, research numeric, commerce numeric,
  storage numeric, research_storage numeric, tax_per_head numeric, growth_mod numeric
);

create function sim.directive_factor(p_directive text, p_kind text) returns numeric
language sql immutable set search_path = '' as $$
  select case p_directive
    when 'industry' then case when p_kind in ('minerals','alloys') then 1.15 when p_kind in ('biomass','research') then 0.90 else 1 end
    when 'growth'   then case when p_kind = 'biomass' then 1.15 when p_kind in ('minerals','alloys','research') then 0.92 else 1 end
    when 'science'  then case when p_kind = 'research' then 1.20 when p_kind in ('minerals','alloys','biomass') then 0.92 else 1 end
    else 1 end
$$;

create function sim.aggregate_for(p_civ uuid) returns sim.aggregate
language plpgsql stable set search_path = '' as $$
declare a sim.aggregate;
begin
  with mods as (
    select e->>'target' as target, sum((e->>'add')::numeric) as add
    from public.research_projects r
    join public.technologies t on t.key = r.technology
    cross join lateral jsonb_array_elements(t.effects) e
    where r.civilization_id = p_civ and r.completed_at is not null
    group by 1
  ), f as (
    select t.*, cf.level, cf.is_online,
      sim.output_at(t, cf.level)
        * case t.planet_modifier when 'solar' then p.mod_solar when 'mineral' then p.mod_mineral
            when 'biomass' then p.mod_biomass when 'research' then p.mod_research else 1 end
        * (1 + coalesce((select add from mods where target = t.output_kind), 0)
             + coalesce((select add from mods where target = t.key), 0))
        * sim.directive_factor(s.directive, t.output_kind) as output
    from public.civilization_facilities cf
    join public.facility_types t on t.key = cf.facility
    join public.civilization_state s on s.civilization_id = cf.civilization_id
    join public.civilizations c on c.id = cf.civilization_id
    join public.planets p on p.id = c.planet_id
    where cf.civilization_id = p_civ and cf.level > 0 and cf.is_online
  )
  select
    coalesce(sum(output) filter (where output_kind = 'power'), 0),
    coalesce(sum(power_draw * level), 0),
    coalesce(sum(f.jobs * level), 0) * (1 + coalesce((select add from mods where target = 'jobs'), 0)),
    coalesce(sum(f.upkeep * level), 0),
    floor(sim.cfg('base_housing') + coalesce(sum(output) filter (where output_kind = 'housing'), 0)),
    coalesce(sum(output) filter (where output_kind = 'minerals'), 0),
    coalesce(sum(output) filter (where output_kind = 'biomass'), 0),
    coalesce(sum(output) filter (where output_kind = 'alloys'), 0),
    coalesce(sum(output * input_minerals) filter (where output_kind = 'alloys'), 0),
    coalesce(sum(output) filter (where output_kind = 'research'), 0),
    coalesce(sum(output) filter (where output_kind = 'credits'), 0),
    round((sim.cfg('base_storage') + coalesce(sum(output) filter (where output_kind = 'storage'), 0))),
    sim.cfg('base_research_storage') + sim.cfg('research_storage_per_lab') * coalesce(sum(level) filter (where output_kind = 'research'), 0),
    sim.cfg('credits_per_head') * (1 + coalesce((select add from mods where target = 'credits'), 0)),
    case (select directive from public.civilization_state where civilization_id = p_civ) when 'growth' then 1.5 else 1 end
  into a from f;
  return a;
end $$;

-- ---------------------------------------------------------------------------
-- Flows: hourly rates for a given instant. Pure arithmetic, called once per segment.
-- ---------------------------------------------------------------------------
create type sim.params as (
  biomass_per_head numeric, participation numeric, arrears_factor numeric, stipend_share numeric,
  growth_share numeric, decline_share numeric, population_floor numeric, reserve_hours numeric);

create type sim.flow as (
  power_ratio numeric, work_ratio numeric, upkeep_ratio numeric, alloy_ratio numeric,
  minerals_out numeric, biomass_out numeric, alloys_out numeric, research_out numeric,
  minerals_use numeric, biomass_use numeric, credits_in numeric, stipend numeric,
  minerals numeric, biomass numeric, alloys numeric, research numeric, credits numeric,
  target_population integer);

create function sim.load_params() returns sim.params
language sql stable set search_path = '' as $$
  select row(sim.cfg('biomass_per_head'), sim.cfg('participation'), sim.cfg('arrears_factor'), sim.cfg('stipend_share'),
    sim.cfg('growth_share'), sim.cfg('decline_share'), sim.cfg('population_floor'), sim.cfg('reserve_hours'))::sim.params
$$;

create function sim.flow_for(a sim.aggregate, k sim.params, p_pop int,
  m numeric, b numeric, al numeric, r numeric, c numeric) returns sim.flow
language plpgsql immutable set search_path = '' as $$
declare f sim.flow; v_common numeric; v_income numeric; v_need numeric;
begin
  f.power_ratio := case when a.demand <= a.supply then 1 else round(a.supply / a.demand, 6) end;
  f.work_ratio := case when a.jobs <= p_pop * k.participation then 1 else round(p_pop * k.participation / a.jobs, 6) end;
  v_common := f.power_ratio * f.work_ratio;

  -- Upkeep is judged at full operation, so the arrears state cannot flicker.
  v_income := p_pop * a.tax_per_head + a.commerce * v_common;
  f.upkeep_ratio := case when c <= 0 and v_income * (1 - k.stipend_share) < a.upkeep then k.arrears_factor else 1 end;
  v_common := v_common * f.upkeep_ratio;
  f.credits_in := round(p_pop * a.tax_per_head + a.commerce * v_common, 6);
  f.stipend := round(f.credits_in * k.stipend_share, 6);
  f.credits := f.credits_in - f.stipend - a.upkeep;
  if c <= 0 and f.credits < 0 then f.credits := 0; end if;

  f.minerals_out := round(a.minerals * v_common, 6);
  v_need := a.alloy_input * v_common;
  f.alloy_ratio := case when a.alloys = 0 or al >= a.storage then 0
                        when m > 0 or v_need <= f.minerals_out then 1
                        else round(f.minerals_out / v_need, 6) end;
  f.alloys_out := round(a.alloys * v_common * f.alloy_ratio, 6);
  f.minerals_use := least(round(v_need * f.alloy_ratio, 6), case when m > 0 then 'infinity'::numeric else f.minerals_out end);
  f.minerals := f.minerals_out - f.minerals_use;
  f.alloys := f.alloys_out;

  f.biomass_out := round(a.biomass * v_common, 6);
  f.biomass_use := round(p_pop * k.biomass_per_head, 6);
  f.biomass := f.biomass_out - f.biomass_use;

  f.research_out := round(a.research * v_common, 6);
  f.research := f.research_out;

  if m >= a.storage and f.minerals > 0 then f.minerals := 0; end if;
  if b >= a.storage and f.biomass > 0 then f.biomass := 0; end if;
  if r >= a.research_storage then f.research := 0; end if;

  f.target_population := case
    when p_pop > a.housing then a.housing
    when b > 0 and (f.biomass_out >= f.biomass_use or b >= k.reserve_hours * f.biomass_use) then a.housing
    when b > 0 then p_pop
    else least(a.housing, greatest(floor(f.biomass_out / k.biomass_per_head), k.population_floor)) end;
  if b <= 0 and f.biomass < 0 then f.biomass := 0; end if;
  return f;
end $$;

-- Hours until a stock meets a boundary, or null if it never will at this rate.
create function sim.hours_to_boundary(p_amount numeric, p_rate numeric, p_cap numeric) returns numeric
language sql immutable set search_path = '' as $$
  select case when p_rate < 0 and p_amount > 0 then p_amount / -p_rate
              when p_rate > 0 and p_cap is not null and p_amount < p_cap then (p_cap - p_amount) / p_rate end
$$;

create function sim.settle(p_amount numeric, p_rate numeric, p_hours numeric, p_cap numeric) returns numeric
language sql immutable set search_path = '' as $$
  -- A stock already above its limit (after storage goes offline) is kept, not destroyed.
  select case when v < 0.001 then 0 when p_cap is not null and p_amount <= p_cap and v > p_cap - 0.001 then p_cap else v end
  from (select round(p_amount + p_rate * p_hours, 6) as v) q
$$;

create function sim.next_grid(p_at timestamptz, p_seconds int) returns timestamptz
language sql stable set search_path = '' as $$
  select to_timestamp(((floor(extract(epoch from p_at) / p_seconds) + 1) * p_seconds)::double precision)
$$;

-- ---------------------------------------------------------------------------
-- History helpers
-- ---------------------------------------------------------------------------
create function sim.record(p_subject_kind text, p_subject uuid, p_kind text, p_payload jsonb, p_at timestamptz) returns void
language sql set search_path = '' as $$
  insert into public.chronicle (subject_kind, subject_id, kind, payload, occurred_at)
  values (p_subject_kind, p_subject, p_kind, p_payload, p_at)
$$;

-- Replaced in the Signal migration, once posts exist.
create function sim.publish_event(p_civ uuid, p_kind text, p_payload jsonb, p_at timestamptz) returns void
language plpgsql set search_path = '' as $$ begin return; end $$;

create function sim.on_facility_completed(p_civ uuid, p_founder uuid, p_facility text, p_level int, p_at timestamptz) returns void
language plpgsql set search_path = '' as $$
declare v jsonb := jsonb_build_object('facility', p_facility, 'level', p_level);
begin
  perform sim.notify(p_founder, 'construction', 'construction.completed', v, null, p_at);
  if p_level = 1 then
    perform sim.record('civilization', p_civ, 'facility.established', v, p_at);
  elsif p_level % 5 = 0 then
    perform sim.record('civilization', p_civ, 'facility.milestone', v, p_at);
    if p_level >= 10 then perform sim.publish_event(p_civ, 'facility.milestone', v, p_at); end if;
  end if;
end $$;

create function sim.on_technology_completed(p_civ uuid, p_founder uuid, p_technology text, p_at timestamptz) returns void
language plpgsql set search_path = '' as $$
declare v jsonb; v_first boolean; v_landmark boolean;
begin
  insert into public.universe_firsts values ('technology', p_technology, p_civ, p_at) on conflict do nothing;
  v_first := found;
  v := jsonb_build_object('technology', p_technology, 'first', v_first);
  perform sim.notify(p_founder, 'research', 'research.completed', v, null, p_at);
  perform sim.record('civilization', p_civ, 'technology.completed', v, p_at);
  select is_landmark into v_landmark from public.technologies where key = p_technology;
  if v_landmark then perform sim.publish_event(p_civ, 'technology.completed', v, p_at); end if;
end $$;

-- ---------------------------------------------------------------------------
-- Reconciliation
-- ---------------------------------------------------------------------------
create function sim.reconcile(p_civ uuid, p_now timestamptz) returns void
language plpgsql set search_path = '' as $$
declare
  s public.civilization_state; k sim.params; a sim.aggregate; f sim.flow;
  t timestamptz; v_end timestamptz; v_order timestamptz; v_tick timestamptz; v_h numeric; v_edge numeric;
  m numeric; b numeric; al numeric; r numeric; c numeric; v_stipend numeric := 0;
  v_founder uuid; v_pop int; v_step int; v_done record; v_mark int; v_guard int := 0; v_max int;
begin
  -- Lock order everywhere: civilization_state, then personal_accounts.
  select * into s from public.civilization_state where civilization_id = p_civ for update;
  if not found or p_now <= s.reconciled_at then return; end if;
  select founder_id into v_founder from public.civilizations where id = p_civ;
  k := sim.load_params();
  v_max := sim.cfg('max_segments')::int;
  t := s.reconciled_at; v_pop := s.population;
  select max(amount) filter (where resource = 'minerals'), max(amount) filter (where resource = 'biomass'),
         max(amount) filter (where resource = 'alloys'), max(amount) filter (where resource = 'research'),
         max(amount) filter (where resource = 'credits')
  into m, b, al, r, c from public.civilization_stocks where civilization_id = p_civ;

  a := sim.aggregate_for(p_civ);
  select min(x) into v_order from (
    select completes_at x from public.construction_orders where civilization_id = p_civ and completed_at is null
    union all select completes_at from public.research_projects where civilization_id = p_civ and completed_at is null) q;

  while t < p_now and v_guard < v_max loop
    v_guard := v_guard + 1;
    f := sim.flow_for(a, k, v_pop, m, b, al, r, c);

    v_tick := case when f.target_population <> v_pop then sim.next_grid(t, 120)
                   when v_pop < a.housing then sim.next_grid(t, 3600) end;
    v_end := least(p_now, v_order, v_tick);
    v_edge := least(sim.hours_to_boundary(m, f.minerals, a.storage), sim.hours_to_boundary(b, f.biomass, a.storage),
                    sim.hours_to_boundary(al, f.alloys, a.storage), sim.hours_to_boundary(r, f.research, a.research_storage),
                    sim.hours_to_boundary(c, f.credits, null));
    if v_edge is not null and v_edge < 1000000 then
      -- Round up to the next millisecond so every pass makes progress.
      v_end := least(v_end, t + (ceil(v_edge * 3600000) + 1)::double precision * interval '1 millisecond');
    end if;
    v_h := extract(epoch from v_end - t) / 3600;

    m := sim.settle(m, f.minerals, v_h, a.storage);
    b := sim.settle(b, f.biomass, v_h, a.storage);
    al := sim.settle(al, f.alloys, v_h, a.storage);
    r := sim.settle(r, f.research, v_h, a.research_storage);
    c := sim.settle(c, f.credits, v_h, null);
    v_stipend := v_stipend + f.stipend * v_h;
    t := v_end;

    if v_tick is not null and t = v_tick and f.target_population <> v_pop then
      if f.target_population > v_pop then
        v_step := ceil(a.housing * k.growth_share * a.growth_mod);
        v_pop := least(f.target_population, v_pop + v_step);
      else
        v_step := ceil(v_pop * k.decline_share);
        v_pop := greatest(f.target_population, v_pop - v_step);
      end if;
      if v_pop > s.peak_population then
        select max(x) into v_mark from unnest(array[500,1000,2500,5000,10000,25000,50000,100000]) x
          where x <= v_pop and x > s.peak_population;
        if v_mark is not null then
          perform sim.record('civilization', p_civ, 'population.milestone', jsonb_build_object('population', v_mark), t);
        end if;
        s.peak_population := v_pop;
      end if;
    end if;

    if v_order is not null and t >= v_order then
      for v_done in update public.construction_orders set completed_at = completes_at
        where civilization_id = p_civ and completed_at is null and completes_at <= t
        returning facility, target_level, completes_at loop
        insert into public.civilization_facilities as cf (civilization_id, facility, level)
        values (p_civ, v_done.facility, v_done.target_level)
        on conflict (civilization_id, facility) do update set level = excluded.level;
        perform sim.on_facility_completed(p_civ, v_founder, v_done.facility, v_done.target_level, v_done.completes_at);
      end loop;
      for v_done in update public.research_projects set completed_at = completes_at
        where civilization_id = p_civ and completed_at is null and completes_at <= t
        returning technology, completes_at loop
        perform sim.on_technology_completed(p_civ, v_founder, v_done.technology, v_done.completes_at);
      end loop;
      a := sim.aggregate_for(p_civ);
      select min(x) into v_order from (
        select completes_at x from public.construction_orders where civilization_id = p_civ and completed_at is null
        union all select completes_at from public.research_projects where civilization_id = p_civ and completed_at is null) q;
    end if;
  end loop;

  update public.civilization_state set population = v_pop, peak_population = s.peak_population, reconciled_at = t
    where civilization_id = p_civ;
  update public.civilization_stocks set amount = case resource when 'minerals' then m when 'biomass' then b
    when 'alloys' then al when 'research' then r else c end where civilization_id = p_civ;
  if v_founder is not null and v_stipend > 0 then
    update public.personal_accounts set credits = credits + round(v_stipend, 6) where user_id = v_founder;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Ledger posting
-- ---------------------------------------------------------------------------
create function sim.post_accrual(p_civ uuid, p_txn uuid) returns void
language plpgsql set search_path = '' as $$
begin
  insert into public.ledger_entries (txn_id, owner_kind, owner_id, resource, amount, balance_after, kind)
  select p_txn, 'civilization', civilization_id, resource, amount - posted, amount, 'production'
  from public.civilization_stocks where civilization_id = p_civ and amount <> posted order by resource;
  update public.civilization_stocks set posted = amount where civilization_id = p_civ and amount <> posted;
end $$;

create function sim.post_stipend(p_user uuid, p_txn uuid) returns void
language plpgsql set search_path = '' as $$
begin
  perform 1 from public.personal_accounts where user_id = p_user for update;
  insert into public.ledger_entries (txn_id, owner_kind, owner_id, resource, amount, balance_after, kind)
  select p_txn, 'person', user_id, 'credits', credits - posted, credits, 'stipend'
  from public.personal_accounts where user_id = p_user and credits <> posted;
  update public.personal_accounts set posted = credits where user_id = p_user and credits <> posted;
end $$;

-- Move a stock and write the ledger in one step. The civilization must already be locked and reconciled.
create function sim.move_stock(p_civ uuid, p_resource text, p_amount numeric, p_kind text, p_ref text, p_txn uuid) returns void
language plpgsql set search_path = '' as $$
declare v_after numeric; v_have numeric;
begin
  if p_amount = 0 then return; end if;
  select amount into v_have from public.civilization_stocks where civilization_id = p_civ and resource = p_resource for update;
  if v_have + p_amount < 0 then
    perform sim.fail('INSUFFICIENT_RESOURCES', format('This needs %s %s. You have %s.',
      to_char(-p_amount, 'FM999,999,999,990'), p_resource, to_char(floor(v_have), 'FM999,999,999,990')));
  end if;
  update public.civilization_stocks set amount = amount + p_amount, posted = posted + p_amount
    where civilization_id = p_civ and resource = p_resource returning amount into v_after;
  insert into public.ledger_entries (txn_id, owner_kind, owner_id, resource, amount, balance_after, kind, reference)
  values (p_txn, 'civilization', p_civ, p_resource, p_amount, v_after, p_kind, p_ref);
end $$;

create function sim.move_personal(p_user uuid, p_amount numeric, p_kind text, p_ref text, p_txn uuid) returns void
language plpgsql set search_path = '' as $$
declare v_after numeric; v_have numeric;
begin
  if p_amount = 0 then return; end if;
  select credits into v_have from public.personal_accounts where user_id = p_user for update;
  if v_have + p_amount < 0 then
    perform sim.fail('INSUFFICIENT_RESOURCES', format('You have %s personal credits.', to_char(floor(v_have), 'FM999,999,999,990')));
  end if;
  update public.personal_accounts set credits = credits + p_amount, posted = posted + p_amount
    where user_id = p_user returning credits into v_after;
  insert into public.ledger_entries (txn_id, owner_kind, owner_id, resource, amount, balance_after, kind, reference)
  values (p_txn, 'person', p_user, 'credits', p_amount, v_after, p_kind, p_ref);
end $$;

create function sim.charge(p_civ uuid, p_cost sim.cost, p_kind text, p_ref text) returns void
language plpgsql set search_path = '' as $$
declare v_txn uuid := gen_random_uuid();
begin
  perform sim.post_accrual(p_civ, v_txn);
  perform sim.move_stock(p_civ, 'minerals', -p_cost.minerals, p_kind, p_ref, v_txn);
  perform sim.move_stock(p_civ, 'biomass', -p_cost.biomass, p_kind, p_ref, v_txn);
  perform sim.move_stock(p_civ, 'alloys', -p_cost.alloys, p_kind, p_ref, v_txn);
  perform sim.move_stock(p_civ, 'research', -p_cost.research, p_kind, p_ref, v_txn);
  perform sim.move_stock(p_civ, 'credits', -p_cost.credits, p_kind, p_ref, v_txn);
end $$;

-- ---------------------------------------------------------------------------
-- Commands (time is always supplied by the public wrappers from the database clock)
-- ---------------------------------------------------------------------------
create function sim.start_construction(p_civ uuid, p_facility text, p_now timestamptz) returns void
language plpgsql set search_path = '' as $$
declare t public.facility_types; v_era public.eras; v_level int; v_cost sim.cost;
begin
  perform sim.reconcile(p_civ, p_now);
  select * into t from public.facility_types where key = p_facility;
  if not found then perform sim.fail('INVALID_INPUT', 'That facility does not exist.'); end if;
  select e.* into v_era from public.civilizations c join public.eras e on e.key = c.era where c.id = p_civ;
  if (select ordinal from public.eras where key = t.era) > v_era.ordinal then
    perform sim.fail('LOCKED', 'That facility belongs to a later era.');
  end if;
  if t.requires_technology is not null and not exists (select 1 from public.research_projects
      where civilization_id = p_civ and technology = t.requires_technology and completed_at is not null) then
    perform sim.fail('LOCKED', format('Research %s first.', (select name from public.technologies where key = t.requires_technology)));
  end if;
  if exists (select 1 from public.construction_orders where civilization_id = p_civ and facility = p_facility and completed_at is null) then
    perform sim.fail('ALREADY_BUILDING', format('%s is already under construction.', t.name));
  end if;
  if (select count(*) from public.construction_orders where civilization_id = p_civ and completed_at is null) >= sim.construction_slots(p_civ) then
    perform sim.fail('NO_CAPACITY', 'Your construction crews are occupied. Wait for current work to finish.');
  end if;
  v_level := coalesce((select level from public.civilization_facilities where civilization_id = p_civ and facility = p_facility), 0) + 1;
  if v_level > v_era.max_facility_level then
    perform sim.fail('LOCKED', format('Level %s is the limit in the %s.', v_era.max_facility_level, v_era.name));
  end if;
  v_cost := sim.facility_cost(p_civ, t, v_level);
  perform sim.charge(p_civ, v_cost, 'construction', p_facility || ':' || v_level);
  insert into public.construction_orders (civilization_id, facility, target_level, started_at, completes_at)
  values (p_civ, p_facility, v_level, p_now, p_now + v_cost.seconds * interval '1 second');
end $$;

create function sim.start_research(p_civ uuid, p_technology text, p_now timestamptz) returns void
language plpgsql set search_path = '' as $$
declare t public.technologies; v_missing text;
begin
  perform sim.reconcile(p_civ, p_now);
  select * into t from public.technologies where key = p_technology;
  if not found then perform sim.fail('INVALID_INPUT', 'That technology does not exist.'); end if;
  if (select ordinal from public.eras where key = t.era) >
     (select e.ordinal from public.civilizations c join public.eras e on e.key = c.era where c.id = p_civ) then
    perform sim.fail('LOCKED', 'That technology belongs to a later era.');
  end if;
  if exists (select 1 from public.research_projects where civilization_id = p_civ and technology = p_technology) then
    perform sim.fail('ALREADY_RESEARCHED', format('%s is already under way or complete.', t.name));
  end if;
  if exists (select 1 from public.research_projects where civilization_id = p_civ and completed_at is null) then
    perform sim.fail('NO_CAPACITY', 'One project at a time. Wait for the current one to finish.');
  end if;
  if coalesce((select level from public.civilization_facilities where civilization_id = p_civ and facility = 'laboratory'), 0) = 0 then
    perform sim.fail('LOCKED', 'Build a research laboratory first.');
  end if;
  select string_agg(n.name, ', ') into v_missing from public.technology_prerequisites q join public.technologies n on n.key = q.requires
    where q.technology = p_technology and not exists (select 1 from public.research_projects r
      where r.civilization_id = p_civ and r.technology = q.requires and r.completed_at is not null);
  if v_missing is not null then perform sim.fail('LOCKED', format('Requires %s.', v_missing)); end if;
  perform sim.charge(p_civ, row(0, t.cost_biomass, 0, t.cost_credits, t.cost_research, t.duration_s)::sim.cost, 'research', p_technology);
  insert into public.research_projects (civilization_id, technology, started_at, completes_at)
  values (p_civ, p_technology, p_now, p_now + t.duration_s * interval '1 second');
end $$;

create function sim.era_progress(p_civ uuid, p_era text) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(q.item order by q.ord), '[]') from (
    select ord, jsonb_build_object('kind', r->>'kind', 'key', r->>'key', 'target', (r->>'target')::int, 'current', cur,
      'met', cur >= (r->>'target')::int) as item
    from public.eras e cross join lateral jsonb_array_elements(e.requirements) with ordinality x(r, ord)
    cross join lateral (select case r->>'kind'
      when 'facility' then coalesce((select level::int from public.civilization_facilities where civilization_id = p_civ and facility = r->>'key'), 0)
      when 'technology' then (select count(*)::int from public.research_projects where civilization_id = p_civ and technology = r->>'key' and completed_at is not null)
      when 'population' then (select population from public.civilization_state where civilization_id = p_civ) else 0 end as cur) c
    where e.key = p_era) q
$$;

create function sim.advance_era(p_civ uuid, p_now timestamptz) returns void
language plpgsql set search_path = '' as $$
declare v_next public.eras; v_founder uuid; v_txn uuid := gen_random_uuid();
begin
  perform sim.reconcile(p_civ, p_now);
  select n.* into v_next from public.civilizations c join public.eras e on e.key = c.era
    join public.eras n on n.ordinal = e.ordinal + 1 where c.id = p_civ;
  if not found or not v_next.is_open then
    perform sim.fail('LOCKED', 'The next era has not opened yet.');
  end if;
  if exists (select 1 from jsonb_array_elements(sim.era_progress(p_civ, v_next.key)) r where not (r->>'met')::boolean) then
    perform sim.fail('REQUIREMENTS_NOT_MET', format('The requirements for the %s are not met yet.', v_next.name));
  end if;
  update public.civilizations set era = v_next.key where id = p_civ returning founder_id into v_founder;
  perform sim.record('civilization', p_civ, 'era.entered', jsonb_build_object('era', v_next.key), p_now);
  perform sim.publish_event(p_civ, 'era.entered', jsonb_build_object('era', v_next.key), p_now);
  if v_next.personal_grant > 0 then
    perform sim.post_stipend(v_founder, v_txn);
    perform sim.move_personal(v_founder, v_next.personal_grant, 'milestone', v_next.key, v_txn);
  end if;
end $$;

create function sim.contribute(p_user uuid, p_civ uuid, p_amount numeric, p_now timestamptz) returns void
language plpgsql set search_path = '' as $$
declare v_txn uuid := gen_random_uuid();
begin
  if p_amount is null or p_amount < 1 or p_amount <> trunc(p_amount) or p_amount > 1000000000000 then
    perform sim.fail('INVALID_INPUT', 'Enter a whole number of credits.');
  end if;
  perform sim.reconcile(p_civ, p_now);
  perform sim.post_accrual(p_civ, v_txn);
  perform sim.post_stipend(p_user, v_txn);
  perform sim.move_personal(p_user, -p_amount, 'contribution', p_civ::text, v_txn);
  perform sim.move_stock(p_civ, 'credits', p_amount, 'contribution', p_user::text, v_txn);
end $$;
