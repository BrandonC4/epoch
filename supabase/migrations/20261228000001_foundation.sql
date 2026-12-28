-- Foundation: internal schema, locked-down defaults, reference data tables, shared helpers.

create schema if not exists sim;
comment on schema sim is 'Internal simulation, ledger and authorisation logic. Never exposed through the API.';

revoke all on schema sim from public, anon, authenticated;

-- Supabase grants broad privileges on new public objects. Clients get nothing unless stated.
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;
alter default privileges revoke execute on functions from public;

-- ---------------------------------------------------------------------------
-- Errors: `message` is a stable code, `detail` is a sentence for the player.
-- ---------------------------------------------------------------------------
create function sim.fail(p_code text, p_detail text) returns void
language plpgsql as $$
begin
  raise exception '%', p_code using errcode = 'P0001', detail = p_detail;
end $$;

-- ---------------------------------------------------------------------------
-- Tunable configuration
-- ---------------------------------------------------------------------------
create table sim.config (
  key text primary key,
  value numeric not null,
  note text not null
);

create function sim.cfg(p_key text) returns numeric
language sql stable set search_path = '' as $$
  select value from sim.config where key = p_key
$$;

create table public.eras (
  key text primary key,
  ordinal smallint not null unique,
  name text not null,
  summary text not null,
  unlocks text[] not null default '{}',
  max_facility_level smallint not null check (max_facility_level > 0),
  requirements jsonb not null default '[]',
  personal_grant numeric(24,6) not null default 0 check (personal_grant >= 0),
  is_open boolean not null default false
);

create table public.technologies (
  key text primary key,
  discipline text not null check (discipline in
    ('energy','engineering','biology','computing','astronomy','economics','transportation','physics')),
  era text not null references public.eras,
  name text not null,
  summary text not null,
  effects jsonb not null default '[]',
  cost_research numeric(24,6) not null check (cost_research >= 0),
  cost_credits numeric(24,6) not null default 0 check (cost_credits >= 0),
  cost_biomass numeric(24,6) not null default 0 check (cost_biomass >= 0),
  duration_s integer not null check (duration_s > 0),
  is_landmark boolean not null default false,
  sort smallint not null
);

create table public.technology_prerequisites (
  technology text not null references public.technologies on delete cascade,
  requires text not null references public.technologies on delete cascade,
  primary key (technology, requires),
  check (technology <> requires)
);

create table public.facility_types (
  key text primary key,
  era text not null references public.eras,
  requires_technology text references public.technologies,
  name text not null,
  summary text not null,
  output_kind text not null check (output_kind in
    ('power','minerals','biomass','alloys','research','credits','housing','storage')),
  output_base numeric(24,6) not null check (output_base > 0),
  output_curve numeric(8,4) not null default 0 check (output_curve >= 0),
  planet_modifier text check (planet_modifier in ('solar','mineral','biomass','research')),
  input_minerals numeric(24,6) not null default 0 check (input_minerals >= 0), -- per unit of output
  power_draw numeric(24,6) not null default 0 check (power_draw >= 0),
  jobs numeric(24,6) not null default 0 check (jobs >= 0),
  upkeep numeric(24,6) not null default 0 check (upkeep >= 0),
  is_automated boolean not null default false, -- output ignores power and workforce
  can_idle boolean not null default true,
  cost_minerals numeric(24,6) not null default 0,
  cost_biomass numeric(24,6) not null default 0,
  cost_credits numeric(24,6) not null default 0,
  cost_alloys numeric(24,6) not null default 0,
  alloys_from_level smallint not null default 1,
  cost_growth numeric(8,4) not null check (cost_growth >= 1),
  duration_s integer not null check (duration_s > 0),
  duration_growth numeric(8,4) not null check (duration_growth >= 1),
  sort smallint not null
);

alter table public.eras enable row level security;
alter table public.technologies enable row level security;
alter table public.technology_prerequisites enable row level security;
alter table public.facility_types enable row level security;
create policy "reference data is readable" on public.eras for select to authenticated using (true);
create policy "reference data is readable" on public.technologies for select to authenticated using (true);
create policy "reference data is readable" on public.technology_prerequisites for select to authenticated using (true);
create policy "reference data is readable" on public.facility_types for select to authenticated using (true);
grant select on public.eras, public.technologies, public.technology_prerequisites, public.facility_types to authenticated;
