#!/bin/bash
# Fires simultaneous commands at the local database and checks nothing is duplicated or overspent.
# Local stack only. Leaves only immutable ledger rows behind.
set -euo pipefail
DB=postgresql://postgres:postgres@127.0.0.1:54622/postgres
U=$(uuidgen | tr A-Z a-z); K=$(uuidgen | tr A-Z a-z); N="race_$RANDOM"
q() { psql "$DB" -qAtX -v ON_ERROR_STOP=1 "$@"; }
as() { q -c "select set_config('request.jwt.claims','{\"sub\":\"$U\"}',false)" -c "$1"; }
cleanup() {
  q >/dev/null <<SQL
create temp table x as select c.id civ, c.planet_id p, pl.system_id s from public.civilizations c join public.planets pl on pl.id=c.planet_id where c.founder_id='$U';
delete from public.posts where civilization_id in (select civ from x);
delete from public.chronicle where subject_id in (select civ from x);
delete from auth.users where id='$U';
delete from public.civilizations where id in (select civ from x);
delete from public.planets where id in (select p from x);
delete from public.star_systems where id in (select s from x);
SQL
}
trap cleanup EXIT
q -c "insert into auth.users (id,instance_id,aud,role,email) values ('$U','00000000-0000-0000-0000-000000000000','authenticated','authenticated','$N@example.test')"
as "select public.register_identity('$N','Race'); select public.survey_planet(); select public.found_civilization('Race $N','',0,0,0);" >/dev/null
for i in $(seq 12); do as "select public.start_construction('solar_array','$K')" >/dev/null 2>&1 & done
for i in $(seq 12); do as "select public.contribute_to_treasury(100,gen_random_uuid())" >/dev/null 2>&1 & done
wait
R=$(q -c "select (select count(*) from public.construction_orders o join public.civilizations c on c.id=o.civilization_id where founder_id='$U')||' '||
 (select count(*) from public.ledger_entries where owner_id='$U' and kind='contribution')||' '||
 (select bool_and(posted=(select coalesce(sum(amount),0) from public.ledger_entries l where l.owner_id=s.civilization_id and l.resource=s.resource)) from public.civilization_stocks s join public.civilizations c on c.id=s.civilization_id where founder_id='$U')")
echo "orders, contributions, ledger balanced: $R"
[ "$R" = "1 2 true" ] && echo PASS || { echo "FAIL: expected 1 2 true"; exit 1; }
