-- Public entry points for identity, onboarding and civilization management.
-- Every function here is SECURITY DEFINER, authorises through sim.require_*, and takes no
-- timestamp, balance or rate from the caller.

-- ---------------------------------------------------------------------------
-- Text rules shared by names, biographies and posts
-- ---------------------------------------------------------------------------
create table sim.blocked_terms (
  pattern text primary key, -- case-insensitive regular expression
  note text
);

create function sim.assert_clean(p_text text) returns void
language plpgsql stable set search_path = '' as $$
begin
  if p_text ~ '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]' or p_text ~ U&'[\200B\200E\200F\202A-\202E\2066-\2069\FEFF]' then
    perform sim.fail('INVALID_INPUT', 'That text contains characters that are not allowed.');
  end if;
  if exists (select 1 from sim.blocked_terms where p_text ~* pattern) then
    perform sim.fail('CONTENT_REJECTED', 'That text is not allowed under the community guidelines.');
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- JSON shapes
-- ---------------------------------------------------------------------------
create function sim.person_json(p public.profiles) returns jsonb
language sql stable set search_path = '' as $$
  select case when p.id is null then null else jsonb_build_object('id', p.id, 'username', p.username,
    'display_name', p.display_name, 'avatar_seed', p.avatar_seed) end
$$;

create function sim.planet_json(p_planet uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'seed', p.seed, 'designation', p.designation, 'classification', p.classification,
    'traits', p.traits, 'system', s.name, 'star_class', s.star_class, 'sector', s.sector, 'x', s.x, 'y', s.y,
    'modifiers', jsonb_build_object('solar', p.mod_solar, 'mineral', p.mod_mineral, 'biomass', p.mod_biomass, 'research', p.mod_research))
  from public.planets p join public.star_systems s on s.id = p.system_id where p.id = p_planet
$$;

create function sim.civilization_card(p_civ uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'name', c.name, 'era', e.name, 'era_ordinal', e.ordinal, 'founded_at', c.founded_at,
    'emblem', jsonb_build_object('field', c.emblem_field, 'mark', c.emblem_mark, 'tone', c.emblem_tone),
    'planet', jsonb_build_object('seed', p.seed, 'designation', p.designation, 'classification', p.classification, 'water', p.traits->'water'),
    'population', s.population, 'dormant', c.founder_id is null or s.last_seen_at < now() - interval '45 days')
  from public.civilizations c join public.eras e on e.key = c.era join public.planets p on p.id = c.planet_id
  join public.civilization_state s on s.civilization_id = c.id where c.id = p_civ
$$;

-- ---------------------------------------------------------------------------
-- Session and onboarding
-- ---------------------------------------------------------------------------
create function public.get_session() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_user(); p public.profiles;
begin
  select * into p from public.profiles where id = v;
  return jsonb_build_object(
    'profile', sim.person_json(p),
    'planet', (select sim.planet_json(id) from public.planets where surveyed_by = v),
    'civilization_id', (select id from public.civilizations where founder_id = v),
    'suspended_until', (select until from sim.suspensions where user_id = v and until > now()));
end $$;

create function public.username_available(p_username text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  perform sim.require_user();
  return p_username ~ '^[a-z][a-z0-9_]{2,19}$'
    and not exists (select 1 from public.profiles where username = p_username)
    and not exists (select 1 from sim.reserved_usernames where username = p_username);
end $$;

create function public.register_identity(p_username text, p_display_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_user(); v_txn uuid := gen_random_uuid(); v_grant numeric := sim.cfg('personal_grant');
begin
  if exists (select 1 from public.profiles where id = v) then return public.get_session(); end if;
  p_display_name := btrim(coalesce(p_display_name, ''));
  if coalesce(p_username, '') !~ '^[a-z][a-z0-9_]{2,19}$' then
    perform sim.fail('INVALID_INPUT', 'Usernames are 3 to 20 characters: letters, numbers and underscores, starting with a letter.');
  end if;
  if char_length(p_display_name) not between 1 and 40 then
    perform sim.fail('INVALID_INPUT', 'Display names are 1 to 40 characters.');
  end if;
  perform sim.assert_clean(p_username); perform sim.assert_clean(p_display_name);
  if exists (select 1 from sim.reserved_usernames where username = p_username) then
    perform sim.fail('USERNAME_TAKEN', 'That username is not available.');
  end if;
  begin
    insert into public.profiles (id, username, display_name, avatar_seed)
    values (v, p_username, p_display_name, floor(random() * 9e15)::bigint);
  exception when unique_violation then
    perform sim.fail('USERNAME_TAKEN', 'That username is not available.');
  end;
  insert into public.player_settings (user_id) values (v);
  insert into public.personal_accounts (user_id) values (v);
  perform sim.move_personal(v, v_grant, 'grant', 'registration', v_txn);
  perform sim.record('person', v, 'person.registered', '{}', now());
  return public.get_session();
end $$;

-- One planet per player, once. There is no re-roll.
create function public.survey_planet() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player();
begin
  perform 1 from public.profiles where id = v for update;
  if not exists (select 1 from public.planets where surveyed_by = v) then
    perform sim.create_system_with_planet(floor(random() * 9e15)::bigint, v);
  end if;
  return public.get_session();
end $$;

create function public.found_civilization(p_name text, p_declaration text, p_field int, p_mark int, p_tone int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_planet uuid; v_civ uuid; v_txn uuid := gen_random_uuid(); v_now timestamptz := clock_timestamp(); x text;
begin
  perform 1 from public.profiles where id = v for update;
  if exists (select 1 from public.civilizations where founder_id = v) then return public.get_session(); end if;
  select id into v_planet from public.planets where surveyed_by = v;
  if v_planet is null then perform sim.fail('NO_PLANET', 'Survey a planet first.'); end if;
  p_name := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
  p_declaration := btrim(coalesce(p_declaration, ''));
  if char_length(p_name) not between 3 and 32 then perform sim.fail('INVALID_INPUT', 'Civilization names are 3 to 32 characters.'); end if;
  if char_length(p_declaration) > 200 then perform sim.fail('INVALID_INPUT', 'Declarations are at most 200 characters.'); end if;
  if p_field not between 0 and 5 or p_mark not between 0 and 11 or p_tone not between 0 and 5 or p_field is null or p_mark is null or p_tone is null then
    perform sim.fail('INVALID_INPUT', 'Choose an emblem.');
  end if;
  perform sim.assert_clean(p_name); perform sim.assert_clean(p_declaration);
  begin
    insert into public.civilizations (founder_id, planet_id, name, declaration, emblem_field, emblem_mark, emblem_tone, era, founded_at)
    values (v, v_planet, p_name, p_declaration, p_field, p_mark, p_tone, 'foundation', v_now) returning id into v_civ;
  exception when unique_violation then
    perform sim.fail('NAME_TAKEN', 'Another civilization already uses that name.');
  end;
  insert into public.civilization_state (civilization_id, population, peak_population, reconciled_at, last_seen_at)
  values (v_civ, sim.cfg('start_population')::int, sim.cfg('start_population')::int, v_now, v_now);
  insert into public.civilization_stocks (civilization_id, resource) select v_civ, unnest(array['minerals','biomass','alloys','research','credits']);
  foreach x in array array['minerals','biomass','credits'] loop
    perform sim.move_stock(v_civ, x, sim.cfg('start_' || x), 'grant', 'founding', v_txn);
  end loop;
  perform sim.record('civilization', v_civ, 'civilization.founded', '{}', v_now);
  perform sim.record('person', v, 'person.founded_civilization', jsonb_build_object('civilization_id', v_civ), v_now);
  return public.get_session();
end $$;

-- ---------------------------------------------------------------------------
-- Snapshot: one read model for Home, infrastructure and research
-- ---------------------------------------------------------------------------
create function sim.effect_json(p_civ uuid, t public.facility_types, p_level int) returns numeric
language sql stable set search_path = '' as $$
  select case when p_level = 0 then 0 else round(sim.output_at(t, p_level)
      * case t.planet_modifier when 'solar' then p.mod_solar when 'mineral' then p.mod_mineral
          when 'biomass' then p.mod_biomass when 'research' then p.mod_research else 1 end
      * (sim.modifier(p_civ, t.output_kind) + sim.modifier(p_civ, t.key) - 1)
      * sim.directive_factor(s.directive, t.output_kind), 2) end
  from public.civilizations c join public.planets p on p.id = c.planet_id
  join public.civilization_state s on s.civilization_id = c.id where c.id = p_civ
$$;

create function sim.snapshot(p_civ uuid, p_user uuid, p_now timestamptz) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  c public.civilizations; s public.civilization_state; e public.eras; n public.eras;
  a sim.aggregate; k sim.params := sim.load_params(); f sim.flow;
  m numeric; b numeric; al numeric; r numeric; cr numeric; v_next timestamptz; v_edge numeric; v_constraints jsonb := '[]';
  v_facilities jsonb; v_research jsonb; v_full text[];
begin
  select * into c from public.civilizations where id = p_civ;
  select * into s from public.civilization_state where civilization_id = p_civ;
  select * into e from public.eras where key = c.era;
  select * into n from public.eras where ordinal = e.ordinal + 1;
  a := sim.aggregate_for(p_civ);
  select max(amount) filter (where resource = 'minerals'), max(amount) filter (where resource = 'biomass'),
         max(amount) filter (where resource = 'alloys'), max(amount) filter (where resource = 'research'),
         max(amount) filter (where resource = 'credits')
  into m, b, al, r, cr from public.civilization_stocks where civilization_id = p_civ;
  f := sim.flow_for(a, k, s.population, m, b, al, r, cr);

  -- When the client's extrapolation stops being valid.
  v_edge := least(sim.hours_to_boundary(m, f.minerals, a.storage), sim.hours_to_boundary(b, f.biomass, a.storage),
                  sim.hours_to_boundary(al, f.alloys, a.storage), sim.hours_to_boundary(r, f.research, a.research_storage),
                  sim.hours_to_boundary(cr, f.credits, null));
  v_next := least(
    (select min(completes_at) from public.construction_orders where civilization_id = p_civ and completed_at is null),
    (select min(completes_at) from public.research_projects where civilization_id = p_civ and completed_at is null),
    case when f.target_population <> s.population then sim.next_grid(s.reconciled_at, 120) end,
    case when v_edge < 100000 then s.reconciled_at + (v_edge * 3600)::double precision * interval '1 second' end);

  if f.power_ratio < 1 then v_constraints := v_constraints || jsonb_build_object('kind', 'power',
    'ratio', f.power_ratio, 'short', round(a.demand - a.supply, 1), 'facility', 'solar_array'); end if;
  if f.work_ratio < 1 then v_constraints := v_constraints || jsonb_build_object('kind', 'workforce',
    'ratio', f.work_ratio, 'short', ceil(a.jobs - s.population * k.participation), 'facility', 'habitation',
    'growing', f.target_population > s.population); end if;
  if f.upkeep_ratio < 1 then v_constraints := v_constraints || jsonb_build_object('kind', 'arrears',
    'ratio', f.upkeep_ratio, 'short', round(a.upkeep - f.credits_in + f.stipend, 0), 'facility', 'habitation'); end if;
  if b <= 0 or f.biomass < 0 and b / -f.biomass < 6 then v_constraints := v_constraints || jsonb_build_object('kind', 'biomass',
    'hours', case when b > 0 then round(b / -f.biomass, 1) else 0 end, 'short', ceil(f.biomass_use - f.biomass_out), 'facility', 'farm'); end if;
  if a.alloys > 0 and al < a.storage and f.alloy_ratio < 1 then v_constraints := v_constraints || jsonb_build_object('kind', 'minerals',
    'ratio', f.alloy_ratio, 'facility', 'extractor'); end if;
  v_full := array_remove(array[case when m >= a.storage and a.minerals > 0 then 'minerals' end,
    case when b >= a.storage and a.biomass > 0 then 'biomass' end, case when al >= a.storage and a.alloys > 0 then 'alloys' end], null);
  if cardinality(v_full) > 0 then v_constraints := v_constraints || jsonb_build_object('kind', 'storage', 'resources', to_jsonb(v_full), 'facility', 'storage'); end if;
  if r >= a.research_storage and a.research > 0 then v_constraints := v_constraints || jsonb_build_object('kind', 'research_storage', 'facility', 'laboratory'); end if;

  select jsonb_agg(jsonb_build_object(
      'key', t.key, 'name', t.name, 'summary', t.summary, 'era', t.era, 'level', coalesce(cf.level, 0),
      'is_online', coalesce(cf.is_online, true), 'can_idle', t.can_idle, 'output_kind', t.output_kind,
      'output', sim.effect_json(p_civ, t, coalesce(cf.level, 0)),
      'next_output', sim.effect_json(p_civ, t, coalesce(cf.level, 0) + 1),
      'input_minerals', t.input_minerals,
      'power', t.power_draw * coalesce(cf.level, 0), 'next_power', t.power_draw * (coalesce(cf.level, 0) + 1),
      'jobs', t.jobs * coalesce(cf.level, 0), 'next_jobs', t.jobs * (coalesce(cf.level, 0) + 1),
      'upkeep', t.upkeep * coalesce(cf.level, 0), 'next_upkeep', t.upkeep * (coalesce(cf.level, 0) + 1),
      'cost', jsonb_build_object('minerals', q.minerals, 'biomass', q.biomass, 'alloys', q.alloys, 'credits', q.credits),
      'seconds', q.seconds, 'at_era_limit', coalesce(cf.level, 0) >= e.max_facility_level,
      'locked_by', case when te.ordinal > e.ordinal then te.name
        when t.requires_technology is not null and not exists (select 1 from public.research_projects x where x.civilization_id = p_civ
          and x.technology = t.requires_technology and x.completed_at is not null) then rt.name end
    ) order by t.sort) into v_facilities
  from public.facility_types t join public.eras te on te.key = t.era
  left join public.technologies rt on rt.key = t.requires_technology
  left join public.civilization_facilities cf on cf.civilization_id = p_civ and cf.facility = t.key
  cross join lateral (select (sim.facility_cost(p_civ, t, coalesce(cf.level, 0) + 1)).*) q
  where te.is_open;

  select jsonb_agg(jsonb_build_object('key', t.key, 'name', t.name, 'summary', t.summary, 'discipline', t.discipline, 'era', t.era,
      'effects', t.effects, 'unlocks', (select coalesce(jsonb_agg(x.name), '[]') from public.facility_types x where x.requires_technology = t.key),
      'cost', jsonb_build_object('research', t.cost_research, 'credits', t.cost_credits, 'biomass', t.cost_biomass),
      'seconds', t.duration_s,
      'requires', (select coalesce(jsonb_agg(p.requires), '[]') from public.technology_prerequisites p where p.technology = t.key),
      'state', case when rp.completed_at is not null then 'complete' when rp.technology is not null then 'active'
        when te.ordinal > e.ordinal then 'later'
        when exists (select 1 from public.technology_prerequisites p where p.technology = t.key and not exists (select 1 from public.research_projects x
          where x.civilization_id = p_civ and x.technology = p.requires and x.completed_at is not null)) then 'locked' else 'available' end,
      'started_at', rp.started_at, 'completes_at', rp.completes_at) order by t.sort) into v_research
  from public.technologies t join public.eras te on te.key = t.era
  left join public.research_projects rp on rp.civilization_id = p_civ and rp.technology = t.key
  where te.is_open;

  return jsonb_build_object(
    'server_time', p_now, 'as_of', s.reconciled_at, 'next_change_at', v_next,
    'civilization', sim.civilization_card(p_civ) || jsonb_build_object('declaration', c.declaration, 'directive', s.directive),
    'planet', sim.planet_json(c.planet_id),
    'resources', jsonb_build_array(
      jsonb_build_object('key','credits','amount',cr,'cap',null,'rate',f.credits,'produced',f.credits_in - f.stipend,'consumed',a.upkeep),
      jsonb_build_object('key','minerals','amount',m,'cap',a.storage,'rate',f.minerals,'produced',f.minerals_out,'consumed',f.minerals_use),
      jsonb_build_object('key','biomass','amount',b,'cap',a.storage,'rate',f.biomass,'produced',f.biomass_out,'consumed',f.biomass_use),
      jsonb_build_object('key','alloys','amount',al,'cap',a.storage,'rate',f.alloys,'produced',f.alloys_out,'consumed',0),
      jsonb_build_object('key','research','amount',r,'cap',a.research_storage,'rate',f.research,'produced',f.research_out,'consumed',0)),
    'power', jsonb_build_object('supply', round(a.supply, 1), 'demand', round(a.demand, 1), 'ratio', f.power_ratio),
    'workforce', jsonb_build_object('available', floor(s.population * k.participation), 'required', ceil(a.jobs), 'ratio', f.work_ratio),
    'population', jsonb_build_object('current', s.population, 'housing', floor(a.housing), 'target', f.target_population),
    'efficiency', round(f.power_ratio * f.work_ratio * f.upkeep_ratio, 4),
    'personal', (select jsonb_build_object('credits', credits, 'rate', f.stipend) from public.personal_accounts where user_id = p_user),
    'constraints', v_constraints,
    'facilities', v_facilities,
    'construction', jsonb_build_object('slots', sim.construction_slots(p_civ), 'orders', (select coalesce(jsonb_agg(jsonb_build_object(
      'facility', o.facility, 'level', o.target_level, 'started_at', o.started_at, 'completes_at', o.completes_at) order by o.completes_at), '[]')
      from public.construction_orders o where o.civilization_id = p_civ and o.completed_at is null)),
    'technologies', v_research,
    'next_era', case when n.key is not null then jsonb_build_object('key', n.key, 'name', n.name, 'summary', n.summary, 'unlocks', to_jsonb(n.unlocks),
      'is_open', n.is_open, 'requirements', sim.era_progress(p_civ, n.key)) end,
    'away', s.away,
    'developments', (select coalesce(jsonb_agg(jsonb_build_object('kind', q.kind, 'payload', q.payload, 'occurred_at', q.occurred_at) order by q.id desc), '[]')
      from (select * from public.chronicle where subject_kind = 'civilization' and subject_id = p_civ order by id desc limit 4) q),
    'unread', (select count(*) from public.notifications where user_id = p_user and read_at is null));
end $$;

-- Reconcile, note any absence worth summarising, and return the snapshot.
create function sim.observe(p_civ uuid, p_user uuid, p_now timestamptz) returns jsonb
language plpgsql set search_path = '' as $$
declare s public.civilization_state; v_now_stocks jsonb;
begin
  perform sim.reconcile(p_civ, p_now);
  select * into s from public.civilization_state where civilization_id = p_civ for update;
  select jsonb_object_agg(resource, floor(amount)) || jsonb_build_object('population', s.population) into v_now_stocks
    from public.civilization_stocks where civilization_id = p_civ;
  if p_now - s.last_seen_at > interval '30 minutes' and s.seen <> '{}' then
    update public.civilization_state set away = jsonb_build_object(
      'since', s.last_seen_at,
      'changes', (select jsonb_object_agg(x.key, (v_now_stocks->>x.key)::numeric - x.value::numeric) from jsonb_each_text(s.seen) x),
      'facilities', (select coalesce(jsonb_agg(jsonb_build_object('facility', facility, 'level', target_level) order by completed_at), '[]')
        from public.construction_orders where civilization_id = p_civ and completed_at > s.last_seen_at),
      'technologies', (select coalesce(jsonb_agg(technology order by completed_at), '[]')
        from public.research_projects where civilization_id = p_civ and completed_at > s.last_seen_at))
    where civilization_id = p_civ;
  end if;
  update public.civilization_state set last_seen_at = p_now, seen = v_now_stocks where civilization_id = p_civ;
  return sim.snapshot(p_civ, p_user, p_now);
end $$;

create function public.get_home() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_user();
begin
  return sim.observe(sim.require_civilization(v), v, clock_timestamp());
end $$;

create function public.dismiss_away() returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.civilization_state set away = null where civilization_id = sim.require_civilization(sim.require_user());
end $$;

create function public.start_construction(p_facility text, p_request uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); c uuid := sim.require_civilization(v);
begin
  if sim.claim(v, p_request, 'construction') then perform sim.start_construction(c, p_facility, clock_timestamp()); end if;
  return sim.observe(c, v, clock_timestamp());
end $$;

create function public.start_research(p_technology text, p_request uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); c uuid := sim.require_civilization(v);
begin
  if sim.claim(v, p_request, 'research') then perform sim.start_research(c, p_technology, clock_timestamp()); end if;
  return sim.observe(c, v, clock_timestamp());
end $$;

create function public.advance_era(p_request uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); c uuid := sim.require_civilization(v);
begin
  if sim.claim(v, p_request, 'era') then perform sim.advance_era(c, clock_timestamp()); end if;
  return sim.observe(c, v, clock_timestamp());
end $$;

create function public.contribute_to_treasury(p_amount numeric, p_request uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); c uuid := sim.require_civilization(v);
begin
  if sim.claim(v, p_request, 'contribution') then perform sim.contribute(v, c, p_amount, clock_timestamp()); end if;
  return sim.observe(c, v, clock_timestamp());
end $$;

create function public.set_directive(p_directive text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); c uuid := sim.require_civilization(v);
begin
  if coalesce(p_directive, '') not in ('balanced','industry','growth','science') then
    perform sim.fail('INVALID_INPUT', 'That directive does not exist.');
  end if;
  perform sim.reconcile(c, clock_timestamp());
  update public.civilization_state set directive = p_directive where civilization_id = c;
  return sim.observe(c, v, clock_timestamp());
end $$;

create function public.set_facility_online(p_facility text, p_online boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); c uuid := sim.require_civilization(v);
begin
  perform sim.reconcile(c, clock_timestamp());
  update public.civilization_facilities cf set is_online = coalesce(p_online, true) from public.facility_types t
    where cf.civilization_id = c and cf.facility = p_facility and t.key = cf.facility and t.can_idle;
  if not found then perform sim.fail('INVALID_INPUT', 'That facility cannot be paused.'); end if;
  return sim.observe(c, v, clock_timestamp());
end $$;

-- ---------------------------------------------------------------------------
-- Records
-- ---------------------------------------------------------------------------
create function public.get_ledger(p_owner_kind text, p_before bigint default null, p_limit int default 40) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_user(); v_owner uuid;
begin
  v_owner := case p_owner_kind when 'person' then v when 'civilization' then sim.require_civilization(v) end;
  if v_owner is null then perform sim.fail('INVALID_INPUT', 'Unknown account.'); end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'resource', q.resource, 'amount', q.amount, 'balance', q.balance_after,
      'kind', q.kind, 'reference', q.reference, 'created_at', q.created_at) order by q.id desc), '[]')
    from (select * from public.ledger_entries where owner_kind = p_owner_kind and owner_id = v_owner
      and (p_before is null or id < p_before) order by id desc limit least(greatest(p_limit, 1), 100)) q);
end $$;

create function public.get_chronicle(p_subject_kind text, p_subject uuid, p_before bigint default null, p_limit int default 40) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform sim.require_user();
  return (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'kind', q.kind, 'payload', q.payload, 'occurred_at', q.occurred_at,
      'civilization', case when q.payload ? 'civilization_id' then sim.civilization_card((q.payload->>'civilization_id')::uuid) end) order by q.id desc), '[]')
    from (select * from public.chronicle where subject_kind = p_subject_kind and subject_id = p_subject
      and (p_before is null or id < p_before) order by id desc limit least(greatest(p_limit, 1), 100)) q);
end $$;

create function public.get_universe(p_query text default null, p_after bigint default null, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_user();
begin
  return jsonb_build_object(
    'charted', (select count(*) from public.star_systems),
    'civilizations', (select count(*) from public.civilizations),
    'systems', (select coalesce(jsonb_agg(q.j order by q.id), '[]') from (
      select s.id, jsonb_build_object('id', s.id, 'name', s.name, 'sector', s.sector, 'star_class', s.star_class, 'x', s.x, 'y', s.y,
        'mine', p.surveyed_by = v, 'designation', p.designation, 'classification', p.classification, 'seed', p.seed, 'water', p.traits->'water',
        'civilization', case when c.id is not null then sim.civilization_card(c.id) end) as j
      from public.star_systems s join public.planets p on p.system_id = s.id left join public.civilizations c on c.planet_id = p.id
      where (p_after is null or s.id > p_after)
        and (coalesce(btrim(p_query), '') = '' or position(lower(btrim(p_query)) in lower(coalesce(c.name, '') || ' ' || p.designation || ' ' || s.sector)) > 0)
      order by s.id limit least(greatest(p_limit, 1), 500)) q));
end $$;

create function public.get_notifications(p_before bigint default null, p_limit int default 40) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_user();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'category', q.category, 'kind', q.kind, 'payload', q.payload,
      'created_at', q.created_at, 'read', q.read_at is not null, 'actor', sim.person_json(p)) order by q.id desc), '[]')
    from (select * from public.notifications where user_id = v and (p_before is null or id < p_before)
      order by id desc limit least(greatest(p_limit, 1), 100)) q left join public.profiles p on p.id = q.actor_id);
end $$;

create function public.mark_notifications_read(p_up_to bigint) returns void
language sql security definer set search_path = '' as $$
  update public.notifications set read_at = now() where user_id = (select auth.uid()) and read_at is null and id <= p_up_to
$$;

create function public.get_settings() returns jsonb
language sql stable security definer set search_path = '' as $$
  select to_jsonb(s) - 'user_id' from public.player_settings s where user_id = (select auth.uid())
$$;

create function public.update_settings(p_settings jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_user();
begin
  update public.player_settings set
    show_wealth = coalesce((p_settings->>'show_wealth')::boolean, show_wealth),
    notify_construction = coalesce((p_settings->>'notify_construction')::boolean, notify_construction),
    notify_research = coalesce((p_settings->>'notify_research')::boolean, notify_research),
    notify_civilization = coalesce((p_settings->>'notify_civilization')::boolean, notify_civilization),
    notify_social = coalesce((p_settings->>'notify_social')::boolean, notify_social)
  where user_id = v;
  return public.get_settings();
end $$;
