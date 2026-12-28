-- Players, the shared universe, civilizations and their history.

-- ---------------------------------------------------------------------------
-- Personal identity
-- ---------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  username text not null check (username ~ '^[a-z][a-z0-9_]{2,19}$'),
  display_name text not null check (char_length(btrim(display_name)) between 1 and 40),
  biography text not null default '' check (char_length(biography) <= 280),
  avatar_seed bigint not null,
  follower_count integer not null default 0 check (follower_count >= 0),
  following_count integer not null default 0 check (following_count >= 0),
  created_at timestamptz not null default now()
);
create unique index profiles_username_key on public.profiles (username);

create table public.player_settings (
  user_id uuid primary key references public.profiles on delete cascade,
  show_wealth boolean not null default false,
  notify_construction boolean not null default true,
  notify_research boolean not null default true,
  notify_civilization boolean not null default true,
  notify_social boolean not null default true
);

create table public.personal_accounts (
  user_id uuid primary key references public.profiles on delete cascade,
  credits numeric(24,6) not null default 0 check (credits >= 0),
  posted numeric(24,6) not null default 0
);

create table sim.reserved_usernames (username text primary key);

-- ---------------------------------------------------------------------------
-- Universe
-- ---------------------------------------------------------------------------
create table public.star_systems (
  id bigint generated always as identity primary key,
  seed bigint not null,
  name text not null,
  star_class text not null,
  sector text not null,
  x numeric(12,3) not null,
  y numeric(12,3) not null,
  created_at timestamptz not null default now()
);

create table public.planets (
  id uuid primary key default gen_random_uuid(),
  system_id bigint not null references public.star_systems,
  seed bigint not null,
  designation text not null,
  classification text not null,
  traits jsonb not null,
  mod_solar numeric(6,4) not null,
  mod_mineral numeric(6,4) not null,
  mod_biomass numeric(6,4) not null,
  mod_research numeric(6,4) not null,
  surveyed_by uuid unique references public.profiles on delete set null,
  created_at timestamptz not null default now(),
  constraint planet_is_balanced check (
    mod_solar + mod_mineral + mod_biomass + mod_research = 4
    and least(mod_solar, mod_mineral, mod_biomass, mod_research) >= 0.85
    and greatest(mod_solar, mod_mineral, mod_biomass, mod_research) <= 1.20)
);
create index planets_system_idx on public.planets (system_id);

-- Deterministic value in [0, 1) for a seed and a named property.
create function sim.roll(p_seed bigint, p_salt text) returns numeric
language sql immutable set search_path = '' as $$
  select (('x' || substr(md5(p_seed::text || ':' || p_salt), 1, 8))::bit(32)::bigint)::numeric / 4294967296
$$;

create function sim.roll_between(p_seed bigint, p_salt text, p_lo numeric, p_hi numeric, p_scale int)
returns numeric language sql immutable set search_path = '' as $$
  select round(p_lo + (p_hi - p_lo) * sim.roll(p_seed, p_salt), p_scale)
$$;

create function sim.system_name(p_seed bigint) returns text
language sql immutable set search_path = '' as $$
  select initcap(
    (array['al','ver','kes','tho','mir','cal','os','hel','ner','sar','ten','ul','vas','ior','pel','cor','dra','eri','lum','qua'])
      [1 + floor(sim.roll(p_seed,'n1') * 20)::int] ||
    (array['a','e','i','o','u','ae','ia','eo'])[1 + floor(sim.roll(p_seed,'n2') * 8)::int] ||
    (array['ris','dan','thos','lyn','mar','vex','ndra','stis','phe','ron','lis','tar','neth','cys','bri','gon'])
      [1 + floor(sim.roll(p_seed,'n3') * 16)::int])
$$;

-- Pure function of the seed: the same seed always describes the same planet.
create function sim.describe_planet(p_seed bigint) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  v_kind text; v_m numeric[]; v_temp numeric[]; v_water numeric[]; v_hab numeric[]; v_terrain text[];
  v_star text; v_radius numeric; v_density numeric; v_mass numeric;
  j1 numeric; j2 numeric; v_o2 numeric; v_co2 numeric; v_ar numeric;
begin
  v_kind := (array['temperate','oceanic','arid','glacial','volcanic','verdant'])
            [1 + floor(sim.roll(p_seed,'class') * 6)::int];
  -- Order: solar, mineral, biomass, research. Every row sums to 4.
  case v_kind
    when 'temperate' then v_m := array[1.00,1.00,1.05,0.95]; v_temp := array[8,19];   v_water := array[45,68]; v_hab := array[78,90];
      v_terrain := array['Broad river plains','Folded highlands','Scattered inland seas'];
    when 'oceanic'   then v_m := array[0.95,0.92,1.13,1.00]; v_temp := array[10,22];  v_water := array[80,94]; v_hab := array[72,86];
      v_terrain := array['Volcanic archipelagos','Shallow continental shelves','Isolated atolls'];
    when 'arid'      then v_m := array[1.15,1.05,0.88,0.92]; v_temp := array[24,38];  v_water := array[6,20];  v_hab := array[62,76];
      v_terrain := array['Wind-carved mesas','Salt basins','Longitudinal dune seas'];
    when 'glacial'   then v_m := array[0.88,1.02,0.95,1.15]; v_temp := array[-32,-9]; v_water := array[38,62]; v_hab := array[60,74];
      v_terrain := array['Continental ice sheets','Fractured glacial valleys','Exposed nunataks'];
    when 'volcanic'  then v_m := array[0.95,1.17,0.90,0.98]; v_temp := array[20,36];  v_water := array[18,36]; v_hab := array[60,73];
      v_terrain := array['Basalt flood plains','Active rift systems','Caldera chains'];
    else                  v_m := array[0.95,0.93,1.17,0.95]; v_temp := array[14,25];  v_water := array[48,70]; v_hab := array[80,92];
      v_terrain := array['Dense lowland canopy','Terraced wetlands','Forested escarpments'];
  end case;
  j1 := sim.roll_between(p_seed,'j1',-0.02,0.02,3);
  j2 := sim.roll_between(p_seed,'j2',-0.02,0.02,3);
  v_star := (array['K5 V','K2 V','G8 V','G2 V','F9 V','M1 V'])[1 + floor(sim.roll(p_seed,'star') * 6)::int];
  v_radius := sim.roll_between(p_seed,'radius',0.78,1.46,2);
  v_density := sim.roll_between(p_seed,'density',0.86,1.12,3);
  v_mass := round(v_density * v_radius ^ 3, 2);
  v_o2 := sim.roll_between(p_seed,'o2',14,26,1);
  v_co2 := sim.roll_between(p_seed,'co2',0.1,2.4,1);
  v_ar := sim.roll_between(p_seed,'ar',0.4,1.8,1);
  return jsonb_build_object(
    'classification', v_kind,
    'mod_solar', v_m[1] + j1, 'mod_mineral', v_m[2] - j1,
    'mod_biomass', v_m[3] + j2, 'mod_research', v_m[4] - j2,
    'star_class', v_star,
    'traits', jsonb_build_object(
      'radius', v_radius,
      'mass', v_mass,
      'gravity', round(v_mass / v_radius ^ 2 * 9.81, 2),
      'temperature', sim.roll_between(p_seed,'temp',v_temp[1],v_temp[2],0),
      'water', sim.roll_between(p_seed,'water',v_water[1],v_water[2],0),
      'habitability', sim.roll_between(p_seed,'hab',v_hab[1],v_hab[2],0),
      'orbital_period', sim.roll_between(p_seed,'orbit',188,512,1),
      'rotation_period', sim.roll_between(p_seed,'spin',16,41,1),
      'terrain', v_terrain[1 + floor(sim.roll(p_seed,'terrain') * 3)::int],
      'atmosphere', jsonb_build_object('N2', 100 - v_o2 - v_co2 - v_ar, 'O2', v_o2, 'CO2', v_co2, 'Ar', v_ar)));
end $$;

-- Systems are placed on an expanding spiral, so growth never moves an existing location.
create function sim.create_system_with_planet(p_seed bigint, p_user uuid) returns uuid
language plpgsql set search_path = '' as $$
declare
  v_desc jsonb := sim.describe_planet(p_seed);
  v_id bigint; v_r numeric; v_a numeric; v_x numeric; v_y numeric; v_planet uuid; v_name text;
begin
  v_name := sim.system_name(p_seed);
  insert into public.star_systems (seed, name, star_class, sector, x, y)
  values (p_seed, v_name, v_desc->>'star_class', '', 0, 0) returning id into v_id;
  v_r := 14 * sqrt(v_id::numeric) + sim.roll(p_seed,'jr') * 6;
  v_a := v_id * 2.399963 + (sim.roll(p_seed,'ja') - 0.5) * 0.3;
  v_x := round(v_r * cos(v_a)::numeric, 3);
  v_y := round(v_r * sin(v_a)::numeric, 3);
  update public.star_systems set x = v_x, y = v_y,
    sector = 'S' || lpad((floor(v_x / 50) + 500)::text, 3, '0') || '.' || lpad((floor(v_y / 50) + 500)::text, 3, '0')
  where id = v_id;
  insert into public.planets (system_id, seed, designation, classification, traits,
                              mod_solar, mod_mineral, mod_biomass, mod_research, surveyed_by)
  values (v_id, p_seed, v_name || ' ' || (array['b','c','d','e'])[1 + floor(sim.roll(p_seed,'orbital') * 4)::int],
          v_desc->>'classification', v_desc->'traits',
          (v_desc->>'mod_solar')::numeric, (v_desc->>'mod_mineral')::numeric,
          (v_desc->>'mod_biomass')::numeric, (v_desc->>'mod_research')::numeric, p_user)
  returning id into v_planet;
  return v_planet;
end $$;

-- ---------------------------------------------------------------------------
-- Civilization identity (public) and state (private)
-- ---------------------------------------------------------------------------
create table public.civilizations (
  id uuid primary key default gen_random_uuid(),
  founder_id uuid unique references public.profiles on delete set null,
  planet_id uuid not null unique references public.planets,
  name text not null check (char_length(btrim(name)) between 3 and 32),
  declaration text not null default '' check (char_length(declaration) <= 200),
  emblem_field smallint not null check (emblem_field between 0 and 5),
  emblem_mark smallint not null check (emblem_mark between 0 and 11),
  emblem_tone smallint not null check (emblem_tone between 0 and 5),
  era text not null references public.eras,
  founded_at timestamptz not null default now()
);
create unique index civilizations_name_key on public.civilizations (lower(name));

create table public.civilization_state (
  civilization_id uuid primary key references public.civilizations on delete cascade,
  population integer not null check (population >= 0),
  peak_population integer not null default 0,
  directive text not null default 'balanced' check (directive in ('balanced','industry','growth','science')),
  reconciled_at timestamptz not null,
  last_seen_at timestamptz not null,
  seen jsonb not null default '{}',
  away jsonb
);

create table public.civilization_stocks (
  civilization_id uuid not null references public.civilizations on delete cascade,
  resource text not null check (resource in ('minerals','biomass','alloys','research','credits')),
  amount numeric(24,6) not null default 0 check (amount >= 0),
  posted numeric(24,6) not null default 0,
  primary key (civilization_id, resource)
);

create table public.civilization_facilities (
  civilization_id uuid not null references public.civilizations on delete cascade,
  facility text not null references public.facility_types,
  level smallint not null check (level >= 0),
  is_online boolean not null default true,
  primary key (civilization_id, facility)
);

create table public.construction_orders (
  id uuid primary key default gen_random_uuid(),
  civilization_id uuid not null references public.civilizations on delete cascade,
  facility text not null references public.facility_types,
  target_level smallint not null,
  started_at timestamptz not null,
  completes_at timestamptz not null,
  completed_at timestamptz,
  check (completes_at > started_at)
);
create unique index one_active_order_per_facility on public.construction_orders (civilization_id, facility) where completed_at is null;
create index construction_completed_idx on public.construction_orders (civilization_id, completed_at);

create table public.research_projects (
  civilization_id uuid not null references public.civilizations on delete cascade,
  technology text not null references public.technologies,
  started_at timestamptz not null,
  completes_at timestamptz not null,
  completed_at timestamptz,
  primary key (civilization_id, technology),
  check (completes_at > started_at)
);
create unique index one_active_research on public.research_projects (civilization_id) where completed_at is null;

-- ---------------------------------------------------------------------------
-- Ledger: append-only, one row per account per movement
-- ---------------------------------------------------------------------------
create table public.ledger_entries (
  id bigint generated always as identity primary key,
  txn_id uuid not null,
  owner_kind text not null check (owner_kind in ('civilization','person')),
  owner_id uuid not null,
  resource text not null,
  amount numeric(24,6) not null check (amount <> 0),
  balance_after numeric(24,6) not null check (balance_after >= 0),
  kind text not null check (kind in ('grant','production','construction','research','stipend','contribution','milestone')),
  reference text,
  created_at timestamptz not null default clock_timestamp()
);
create index ledger_owner_idx on public.ledger_entries (owner_kind, owner_id, id desc);

create function sim.refuse_change() returns trigger language plpgsql as $$
begin
  raise exception 'LEDGER_IMMUTABLE' using detail = 'Ledger entries cannot be changed.';
end $$;
create trigger ledger_is_append_only before update or delete on public.ledger_entries
  for each row execute function sim.refuse_change();
create trigger ledger_no_truncate before truncate on public.ledger_entries
  for each statement execute function sim.refuse_change();

-- ---------------------------------------------------------------------------
-- History. Payloads hold entity keys and counts, never personal details.
-- ---------------------------------------------------------------------------
create table public.chronicle (
  id bigint generated always as identity primary key,
  subject_kind text not null check (subject_kind in ('person','civilization')),
  subject_id uuid not null,
  kind text not null,
  payload jsonb not null default '{}',
  occurred_at timestamptz not null default now()
);
create index chronicle_subject_idx on public.chronicle (subject_kind, subject_id, id desc);

create table public.universe_firsts (
  kind text not null,
  key text not null,
  civilization_id uuid not null references public.civilizations,
  occurred_at timestamptz not null,
  primary key (kind, key)
);

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------
create table public.notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles on delete cascade,
  category text not null check (category in ('construction','research','civilization','social')),
  kind text not null,
  payload jsonb not null default '{}',
  actor_id uuid references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index notifications_user_idx on public.notifications (user_id, id desc);
create index notifications_unread_idx on public.notifications (user_id) where read_at is null;

create function sim.notify(p_user uuid, p_category text, p_kind text, p_payload jsonb,
                           p_actor uuid, p_at timestamptz) returns void
language sql set search_path = '' as $$
  insert into public.notifications (user_id, category, kind, payload, actor_id, created_at)
  select s.user_id, p_category, p_kind, p_payload, p_actor, p_at
  from public.player_settings s
  where s.user_id = p_user and p_user is distinct from p_actor
    and case p_category
      when 'construction' then s.notify_construction when 'research' then s.notify_research
      when 'civilization' then s.notify_civilization else s.notify_social end
$$;

-- ---------------------------------------------------------------------------
-- Command support: idempotency and rate limits
-- ---------------------------------------------------------------------------
create table sim.commands (
  user_id uuid not null references public.profiles on delete cascade,
  key uuid not null,
  action text not null,
  created_at timestamptz not null default now(),
  primary key (user_id, key)
);

-- True the first time a key is used. A concurrent duplicate waits, then sees false.
create function sim.claim(p_user uuid, p_key uuid, p_action text) returns boolean
language plpgsql set search_path = '' as $$
declare v_action text;
begin
  if p_key is null then perform sim.fail('INVALID_INPUT', 'A request key is required.'); end if;
  insert into sim.commands (user_id, key, action) values (p_user, p_key, p_action) on conflict do nothing;
  if found then return true; end if;
  select action into v_action from sim.commands where user_id = p_user and key = p_key;
  if v_action is distinct from p_action then
    perform sim.fail('INVALID_INPUT', 'That request key was used for a different action.');
  end if;
  return false;
end $$;

create table sim.rate_limits (
  user_id uuid not null references public.profiles on delete cascade,
  action text not null,
  window_start timestamptz not null,
  hits integer not null,
  primary key (user_id, action)
);

create function sim.throttle(p_user uuid, p_action text, p_max int, p_window interval) returns void
language plpgsql set search_path = '' as $$
declare v_hits int;
begin
  insert into sim.rate_limits as r values (p_user, p_action, now(), 1)
  on conflict (user_id, action) do update set
    hits = case when r.window_start < now() - p_window then 1 else r.hits + 1 end,
    window_start = case when r.window_start < now() - p_window then now() else r.window_start end
  returning hits into v_hits;
  if v_hits > p_max then
    perform sim.fail('RATE_LIMITED', 'You are doing that too often. Try again shortly.');
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Authorisation helpers
-- ---------------------------------------------------------------------------
create table sim.suspensions (
  user_id uuid primary key references public.profiles on delete cascade,
  until timestamptz not null,
  reason text not null
);
create table sim.staff (
  user_id uuid primary key references public.profiles on delete cascade,
  granted_at timestamptz not null default now()
);

create function sim.require_user() returns uuid
language plpgsql stable set search_path = '' as $$
declare v uuid := auth.uid();
begin
  if v is null then perform sim.fail('NOT_AUTHENTICATED', 'Sign in to continue.'); end if;
  return v;
end $$;

create function sim.require_player() returns uuid
language plpgsql stable set search_path = '' as $$
declare v uuid := sim.require_user();
begin
  if not exists (select 1 from public.profiles where id = v) then
    perform sim.fail('NO_IDENTITY', 'Establish your identity first.');
  end if;
  if exists (select 1 from sim.suspensions where user_id = v and until > now()) then
    perform sim.fail('SUSPENDED', 'This account is suspended. Contact support for details.');
  end if;
  return v;
end $$;

create function sim.require_civilization(p_user uuid) returns uuid
language plpgsql stable set search_path = '' as $$
declare v uuid;
begin
  select id into v from public.civilizations where founder_id = p_user;
  if v is null then perform sim.fail('NO_CIVILIZATION', 'Found your civilization first.'); end if;
  return v;
end $$;

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------
create function public.governs(p_civilization uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.civilizations where id = p_civilization and founder_id = auth.uid())
$$;
grant execute on function public.governs(uuid) to authenticated;

do $$ declare t text; begin
  foreach t in array array['profiles','player_settings','personal_accounts','star_systems','planets','civilizations',
    'civilization_state','civilization_stocks','civilization_facilities','construction_orders','research_projects',
    'ledger_entries','chronicle','universe_firsts','notifications'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

create policy "profiles are public to players" on public.profiles for select to authenticated using (true);
create policy "own settings" on public.player_settings for select to authenticated using (user_id = (select auth.uid()));
create policy "own account" on public.personal_accounts for select to authenticated using (user_id = (select auth.uid()));
create policy "charted systems are public" on public.star_systems for select to authenticated using (true);
create policy "planets are public" on public.planets for select to authenticated using (true);
create policy "civilizations are public" on public.civilizations for select to authenticated using (true);
create policy "governor reads state" on public.civilization_state for select to authenticated using (public.governs(civilization_id));
create policy "governor reads stocks" on public.civilization_stocks for select to authenticated using (public.governs(civilization_id));
create policy "governor reads facilities" on public.civilization_facilities for select to authenticated using (public.governs(civilization_id));
create policy "governor reads orders" on public.construction_orders for select to authenticated using (public.governs(civilization_id));
create policy "governor reads research" on public.research_projects for select to authenticated using (public.governs(civilization_id));
create policy "owner reads ledger" on public.ledger_entries for select to authenticated using (
  case owner_kind when 'person' then owner_id = (select auth.uid()) else public.governs(owner_id) end);
create policy "history is public" on public.chronicle for select to authenticated using (true);
create policy "firsts are public" on public.universe_firsts for select to authenticated using (true);
create policy "own notifications" on public.notifications for select to authenticated using (user_id = (select auth.uid()));
