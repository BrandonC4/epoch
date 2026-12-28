begin;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;
select plan(54);

create function pg_temp.act_as(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true) $$;
create function pg_temp.player(p_name text) returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, instance_id, aud, role, email) values (v, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', p_name || '@example.test');
  perform pg_temp.act_as(v);
  perform public.register_identity(p_name, initcap(p_name));
  perform public.survey_planet();
  perform public.found_civilization('Commonwealth ' || p_name, 'We begin.', 0, 1, 2);
  return v;
end $$;
create temp table ids (name text primary key, id uuid, civ uuid);
grant select on ids to authenticated, anon;
insert into ids (name, id) select n, pg_temp.player(n) from unnest(array['ada','ben','cyd','dot']) n;
update ids set civ = c.id from public.civilizations c where c.founder_id = ids.id;
create function pg_temp.u(n text) returns uuid language sql as $$ select id from ids where name = n $$;

-- Surface
select is((select count(*)::int from information_schema.role_table_grants where table_schema = 'public' and grantee in ('anon','authenticated') and privilege_type <> 'SELECT'), 0, 'clients cannot write to any table');
select is((select count(*)::int from information_schema.role_table_grants where table_schema = 'public' and grantee = 'anon'), 0, 'signed-out clients can read nothing');
select is((select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity), 0, 'every public table has row level security');
select ok(not has_schema_privilege('authenticated', 'sim', 'usage'), 'the simulation schema is unreachable');
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','sim') and has_function_privilege('anon', p.oid, 'execute')
  and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 0, 'signed-out clients can call nothing');
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prosecdef and not coalesce(array_to_string(p.proconfig, ',') like '%search_path=%', false)), 0, 'every privileged function pins its search path');

-- Row isolation, as the real client role
select pg_temp.act_as(pg_temp.u('ada'));
set local role authenticated;
select is((select count(*)::int from public.civilization_stocks), 5, 'a governor sees only their own stocks');
select is((select count(*)::int from public.personal_accounts), 1, 'personal accounts are private');
select is((select count(*)::int from public.ledger_entries where owner_id <> all (select unnest(array[id, civ]) from ids where name = 'ada')), 0, 'ledgers are private');
select is((select count(*)::int from public.profiles where id in (select id from ids)), 4, 'profiles are public to players');
select throws_ok('update public.civilization_stocks set amount = 1e9', '42501', null, 'balances cannot be written');
select throws_ok($$insert into public.posts (kind, body) values ('system', 'x')$$, '42501', null, 'system publications cannot be forged');
select throws_ok($$select sim.reconcile(gen_random_uuid(), now())$$, '42501', null, 'internal functions cannot be called');
reset role;
select pg_temp.act_as(null);
select throws_ok('select public.get_home()', 'P0001', 'NOT_AUTHENTICATED', 'a session is required');

-- Ledger
select pg_temp.act_as(pg_temp.u('ada'));
select public.start_construction('solar_array', '00000000-0000-0000-0000-0000000000a1');
create temp table m1 as select count(*) n, (select sum(posted) from public.civilization_stocks) p from public.ledger_entries;
select public.start_construction('solar_array', '00000000-0000-0000-0000-0000000000a1');
select results_eq('select count(*), (select sum(posted) from public.civilization_stocks) from public.ledger_entries', 'select n, p from m1', 'a retried command charges once');
select throws_ok($$select public.start_research('hydroponics', '00000000-0000-0000-0000-0000000000a1')$$, 'P0001', 'INVALID_INPUT', 'a request key cannot be reused for another action');
select public.contribute_to_treasury(100, gen_random_uuid());
select throws_ok('select public.contribute_to_treasury(1000000, gen_random_uuid())', 'P0001', 'INSUFFICIENT_RESOURCES', 'overspending is refused');
select throws_ok('select public.contribute_to_treasury(-50, gen_random_uuid())', 'P0001', 'INVALID_INPUT', 'negative transfers are refused');
select throws_ok($$select public.contribute_to_treasury('NaN', gen_random_uuid())$$, 'P0001', null, 'not-a-number transfers are refused');
select throws_ok('select public.contribute_to_treasury(0.5, gen_random_uuid())', 'P0001', 'INVALID_INPUT', 'fractional transfers are refused');
select is((select sum(amount) from public.ledger_entries where kind = 'contribution'), 0::numeric, 'a transfer creates and destroys nothing');
select is((select count(*)::int from public.civilization_stocks s where s.posted <> coalesce((select sum(amount) from public.ledger_entries l where l.owner_kind = 'civilization' and l.owner_id = s.civilization_id and l.resource = s.resource), 0)), 0, 'treasuries equal the sum of their ledger');
select is((select count(*)::int from public.personal_accounts a where a.posted <> (select sum(amount) from public.ledger_entries l where l.owner_kind = 'person' and l.owner_id = a.user_id)), 0, 'personal accounts equal the sum of their ledger');
select throws_ok('update public.ledger_entries set amount = 1', 'P0001', 'LEDGER_IMMUTABLE', 'ledger entries cannot be edited');
select throws_ok('delete from public.ledger_entries', 'P0001', 'LEDGER_IMMUTABLE', 'ledger entries cannot be deleted');

-- Identity rules
select throws_ok($$select public.register_identity('admin', 'x') from (select pg_temp.act_as(gen_random_uuid())) q$$, 'P0001', 'USERNAME_TAKEN', 'reserved usernames are refused');
select pg_temp.act_as(pg_temp.u('ada'));
select is((public.survey_planet()->'planet'->>'id'), (select id::text from public.planets where surveyed_by = pg_temp.u('ada')), 'planets cannot be re-rolled');

-- Signal
select public.create_post('First light over #Foundation, @ben', '00000000-0000-0000-0000-0000000000b1');
select public.create_post('First light over #Foundation, @ben', '00000000-0000-0000-0000-0000000000b1');
select is((select count(*)::int from public.posts where kind = 'player' and author_id = pg_temp.u('ada')), 1, 'a retried post publishes once');
select is((select count(*)::int from public.notifications where user_id = pg_temp.u('ben') and kind = 'social.mention'), 1, 'mentions notify');
select throws_ok($$select public.create_post(repeat('x', 501), gen_random_uuid())$$, 'P0001', 'INVALID_INPUT', 'long posts are refused');
select throws_ok($$select public.create_post('   ', gen_random_uuid())$$, 'P0001', 'INVALID_INPUT', 'empty posts are refused');
select pg_temp.act_as(pg_temp.u('ben'));
select public.create_post('Welcome', '00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000b1');
select public.set_reaction('00000000-0000-0000-0000-0000000000b1', true);
select is(public.set_reaction('00000000-0000-0000-0000-0000000000b1', true), 1, 'reactions count once per person');
select is((select reply_count from public.posts where id = '00000000-0000-0000-0000-0000000000b1'), 1, 'replies are counted');
select throws_ok($$select public.delete_post('00000000-0000-0000-0000-0000000000b1')$$, 'P0001', 'NOT_FOUND', 'only the author can delete a post');

-- Reposts and quotes
select pg_temp.act_as(pg_temp.u('cyd'));
select is(public.set_repost('00000000-0000-0000-0000-0000000000b1', true), 1, 'a repost is counted');
select is(public.set_repost('00000000-0000-0000-0000-0000000000b1', true), 1, 'reposts count once per person');
select pg_temp.act_as(pg_temp.u('dot'));
select public.set_follow('person', pg_temp.u('cyd'), true);
select is((select x->'reposted_by'->>'username' from jsonb_array_elements(public.get_feed('following', null, 50)->'items') x where x->>'id' = '00000000-0000-0000-0000-0000000000b1'), 'cyd', 'followers see who reposted');
select is((select count(*)::int from jsonb_array_elements(public.get_posts(pg_temp.u('cyd'), null, null, null, 50)) x where x->>'id' = '00000000-0000-0000-0000-0000000000b1'), 1, 'a repost appears on the profile');
select is(public.create_post('Quoting', '00000000-0000-0000-0000-0000000000b7', null, 'post', '00000000-0000-0000-0000-0000000000b1')->'attachment'->'post'->'author'->>'username', 'ada', 'a quote embeds the original');
select throws_ok($$select public.create_post('Quoting', gen_random_uuid(), null, 'post', gen_random_uuid()::text)$$, 'P0001', 'NOT_FOUND', 'a missing post cannot be quoted');
select ok((public.get_explore()->'tags') @> '[{"tag":"foundation"}]', 'explore lists tags in use');
select ok(not exists (select 1 from jsonb_array_elements(public.get_explore()->'people') x where x->>'username' in ('dot','cyd')), 'suggestions leave out yourself and people you follow');
select pg_temp.act_as(pg_temp.u('cyd'));
select is(public.set_repost('00000000-0000-0000-0000-0000000000b1', false), 0, 'a repost can be undone');
select pg_temp.act_as(pg_temp.u('dot'));
select public.set_follow('person', pg_temp.u('cyd'), false);
select public.delete_post('00000000-0000-0000-0000-0000000000b7');

-- Feed pagination
do $$ declare i int; begin perform pg_temp.act_as(pg_temp.u('cyd'));
  for i in 1..25 loop perform public.create_post('Survey note ' || i, gen_random_uuid()); end loop; end $$;
create temp table pages as with recursive p as (
  select public.get_feed('for_you', null, 7) as j union all select public.get_feed('for_you', j->'cursor', 7) from p where j->>'cursor' is not null)
  select x->>'id' as id from p, jsonb_array_elements(j->'items') x;
select is((select count(*) - count(distinct id) from pages)::int, 0, 'feed pages never repeat a post');
select is((select count(*)::int from pages), (select count(*)::int from public.posts where parent_id is null and deleted_at is null and hidden_at is null), 'feed pages reach every post');

-- Blocking, reporting, moderation
select pg_temp.act_as(pg_temp.u('ada'));
select public.set_block(pg_temp.u('ben'), true);
select is(jsonb_array_length(public.get_thread('00000000-0000-0000-0000-0000000000b1')->'replies'), 0, 'blocked players disappear');
select pg_temp.act_as(pg_temp.u('ben'));
select throws_ok($$select public.create_post('hey', gen_random_uuid(), '00000000-0000-0000-0000-0000000000b1')$$, 'P0001', 'NOT_FOUND', 'blocked players cannot reply');
select throws_ok('select public.mod_queue()', 'P0001', 'FORBIDDEN', 'moderation is restricted');
do $$ declare n text; begin foreach n in array array['ben','cyd','dot'] loop perform pg_temp.act_as(pg_temp.u(n)); perform public.report('post', '00000000-0000-0000-0000-0000000000b1', 'spam'); end loop; end $$;
select ok((select hidden_at is not null from public.posts where id = '00000000-0000-0000-0000-0000000000b1'), 'three reports hide a post pending review');
insert into sim.staff (user_id) values (pg_temp.u('dot'));
select public.mod_resolve('post', '00000000-0000-0000-0000-0000000000b1', 'suspend', 'test', 3);
select pg_temp.act_as(pg_temp.u('ada'));
select throws_ok($$select public.create_post('again', gen_random_uuid())$$, 'P0001', 'SUSPENDED', 'suspended players cannot publish');

-- Privacy
select pg_temp.act_as(pg_temp.u('cyd'));
select is(public.get_profile('dot')->'wealth', 'null'::jsonb, 'wealth is hidden by default');

-- Deletion
select throws_ok($$select public.delete_account('wrong')$$, 'P0001', 'INVALID_INPUT', 'deletion must be confirmed');
select public.delete_account('cyd');
select is((select count(*)::int from public.profiles where username = 'cyd') + (select count(*)::int from public.posts where body like 'Survey note%') + (select count(*)::int from auth.users where id = pg_temp.u('cyd')), 0, 'deletion removes the person and their words');
select is((select founder_id is null and declaration = '' from public.civilizations where id = (select civ from ids where name = 'cyd')), true, 'the civilization remains, without its founder');
select * from finish();
rollback;
