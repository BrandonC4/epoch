-- Reposts, quotes and an explore page. Every count is a count of real rows.

create table public.reposts (
  post_id uuid not null references public.posts on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  created_at timestamptz not null default clock_timestamp(),
  primary key (post_id, user_id)
);
create index reposts_user_idx on public.reposts (user_id, created_at desc);
alter table public.reposts enable row level security;

alter table public.posts add column repost_count integer not null default 0 check (repost_count >= 0);
alter table public.posts drop constraint posts_attachment_kind_check;
alter table public.posts add constraint posts_attachment_kind_check check (attachment_kind in ('civilization','technology','post'));

-- Kept by trigger so that account deletion, which cascades, stays correct too.
create function sim.count_reposts() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then update public.posts set repost_count = repost_count + 1 where id = new.post_id;
  else update public.posts set repost_count = greatest(repost_count - 1, 0) where id = old.post_id; end if;
  return null;
end $$;
create trigger reposts_are_counted after insert or delete on public.reposts for each row execute function sim.count_reposts();

-- A quoted post is embedded one level deep, and disappears with the original.
create function sim.quoted_json(p_post uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'created_at', p.created_at, 'event_kind', p.event_kind, 'event_payload', p.event_payload,
    'removed', gone, 'body', case when gone then '' else p.body end,
    'author', case when not gone then (select sim.person_json(a) from public.profiles a where a.id = p.author_id) end,
    'civilization', case when not gone and p.civilization_id is not null then sim.civilization_card(p.civilization_id) end)
  from public.posts p, lateral (select p.deleted_at is not null or p.hidden_at is not null or public.blocked_with(p.author_id) as gone) g
  where p.id = p_post
$$;

create or replace function sim.post_json(p public.posts, p_viewer uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'kind', p.kind, 'created_at', p.created_at,
    'removed', p.deleted_at is not null or p.hidden_at is not null,
    'body', case when p.deleted_at is null and p.hidden_at is null then p.body else '' end,
    'author', case when p.deleted_at is null and p.hidden_at is null then (select sim.person_json(a) from public.profiles a where a.id = p.author_id) end,
    'civilization', case when p.civilization_id is not null then sim.civilization_card(p.civilization_id) end,
    'event_kind', p.event_kind, 'event_payload', p.event_payload, 'parent_id', p.parent_id, 'root_id', p.root_id,
    'attachment', case when p.deleted_at is null and p.hidden_at is null then case p.attachment_kind
      when 'civilization' then jsonb_build_object('kind', 'civilization', 'civilization', sim.civilization_card(p.attachment_ref::uuid))
      when 'technology' then (select jsonb_build_object('kind', 'technology', 'key', t.key, 'name', t.name, 'summary', t.summary, 'discipline', t.discipline)
        from public.technologies t where t.key = p.attachment_ref)
      when 'post' then jsonb_build_object('kind', 'post', 'post', sim.quoted_json(p.attachment_ref::uuid)) end end,
    'reply_count', p.reply_count, 'reaction_count', p.reaction_count, 'repost_count', p.repost_count,
    'reposted', exists (select 1 from public.reposts r where r.post_id = p.id and r.user_id = p_viewer),
    'reacted', exists (select 1 from public.reactions r where r.post_id = p.id and r.user_id = p_viewer),
    'bookmarked', exists (select 1 from public.bookmarks b where b.post_id = p.id and b.user_id = p_viewer),
    'mine', p.author_id is not distinct from p_viewer and p.author_id is not null)
$$;

create or replace function public.create_post(p_body text, p_request uuid, p_parent uuid default null,
  p_attachment_kind text default null, p_attachment_ref text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_parent public.posts; v_quoted public.posts; v_post public.posts; v_civ uuid; m record;
begin
  -- The request key is also the post id, so a retry finds the original.
  if not sim.claim(v, p_request, 'post') then
    select * into v_post from public.posts where id = p_request and author_id = v;
    return sim.post_json(v_post, v);
  end if;
  perform sim.throttle(v, 'post', 30, interval '1 hour');
  p_body := btrim(coalesce(p_body, ''));
  if char_length(p_body) not between 1 and 500 then perform sim.fail('INVALID_INPUT', 'Posts are 1 to 500 characters.'); end if;
  perform sim.assert_clean(p_body);
  select id into v_civ from public.civilizations where founder_id = v;
  if p_parent is not null then
    select * into v_parent from public.posts where id = p_parent and deleted_at is null and hidden_at is null for update;
    if not found or public.blocked_with(v_parent.author_id) then perform sim.fail('NOT_FOUND', 'That post is no longer available.'); end if;
  end if;
  if p_attachment_kind = 'civilization' then
    if not exists (select 1 from public.civilizations where id::text = p_attachment_ref) then perform sim.fail('INVALID_INPUT', 'That civilization does not exist.'); end if;
  elsif p_attachment_kind = 'technology' then
    if not exists (select 1 from public.research_projects where civilization_id = v_civ and technology = p_attachment_ref) then
      perform sim.fail('INVALID_INPUT', 'You can only attach your own research.'); end if;
  elsif p_attachment_kind = 'post' then
    select * into v_quoted from public.posts where id::text = p_attachment_ref and deleted_at is null and hidden_at is null;
    if not found or public.blocked_with(v_quoted.author_id) then perform sim.fail('NOT_FOUND', 'That post is no longer available.'); end if;
  elsif p_attachment_kind is not null then perform sim.fail('INVALID_INPUT', 'That attachment is not supported.');
  end if;
  insert into public.posts (id, kind, author_id, civilization_id, body, parent_id, root_id, attachment_kind, attachment_ref)
  values (p_request, 'player', v, v_civ, p_body, p_parent, coalesce(v_parent.root_id, v_parent.id), p_attachment_kind, p_attachment_ref)
  returning * into v_post;
  insert into public.post_tags (tag, post_id)
    select distinct lower(x[1]), v_post.id from regexp_matches(p_body, '#([A-Za-z0-9_]{2,40})', 'g') x limit 10;
  if p_parent is not null then
    update public.posts set reply_count = reply_count + 1 where id = p_parent;
    perform sim.notify(v_parent.author_id, 'social', 'social.reply', jsonb_build_object('post_id', v_post.id, 'excerpt', left(p_body, 120)), v, now());
  end if;
  if v_quoted.author_id is not null and v_quoted.author_id is distinct from v_parent.author_id then
    perform sim.notify(v_quoted.author_id, 'social', 'social.quote', jsonb_build_object('post_id', v_post.id, 'excerpt', left(p_body, 120)), v, now());
  end if;
  for m in select distinct p.id from regexp_matches(p_body, '@([a-z][a-z0-9_]{2,19})', 'g') x join public.profiles p on p.username = x[1]
    where p.id is distinct from v_parent.author_id and p.id is distinct from v_quoted.author_id and not public.blocked_with(p.id) limit 10 loop
    perform sim.notify(m.id, 'social', 'social.mention', jsonb_build_object('post_id', v_post.id, 'excerpt', left(p_body, 120)), v, now());
  end loop;
  return sim.post_json(v_post, v);
end $$;

create function public.set_repost(p_post uuid, p_on boolean) returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_post public.posts;
begin
  perform sim.throttle(v, 'repost', 120, interval '1 hour');
  select * into v_post from public.posts where id = p_post and deleted_at is null and hidden_at is null for update;
  if not found or public.blocked_with(v_post.author_id) then perform sim.fail('NOT_FOUND', 'That post is no longer available.'); end if;
  if p_on then
    insert into public.reposts (post_id, user_id) values (p_post, v) on conflict do nothing;
    if found and not exists (select 1 from public.notifications where user_id = v_post.author_id and actor_id = v
        and kind = 'social.repost' and payload->>'post_id' = p_post::text) then
      perform sim.notify(v_post.author_id, 'social', 'social.repost', jsonb_build_object('post_id', p_post, 'excerpt', left(v_post.body, 120)), v, now());
    end if;
  else delete from public.reposts where post_id = p_post and user_id = v; end if;
  return (select repost_count from public.posts where id = p_post);
end $$;

-- As before, with posts repeated by the people you follow. Each post appears once, at its latest repost.
create or replace function public.get_feed(p_feed text, p_cursor jsonb default null, p_limit int default 20) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_civ uuid; v_items jsonb; v_last jsonb; v_n int := least(greatest(p_limit, 1), 50);
begin
  if coalesce(p_feed, '') not in ('for_you','following','local','discover','saved') then perform sim.fail('INVALID_INPUT', 'That feed does not exist.'); end if;
  select id into v_civ from public.civilizations where founder_id = v;
  with shared as (
    select distinct on (post_id) post_id, user_id, created_at from (
      select r.* from public.reposts r where p_feed in ('for_you','following') and (r.user_id = v or exists (
        select 1 from public.follows f where f.follower_id = v and f.target_kind = 'person' and f.target_id = r.user_id))
      order by r.created_at desc limit 500) x order by post_id, created_at desc
  ), recent as (
    select p.id from public.posts p
    where p.deleted_at is null and p.hidden_at is null and not public.blocked_with(p.author_id)
      and case p_feed when 'saved' then exists (select 1 from public.bookmarks b where b.user_id = v and b.post_id = p.id) else p.parent_id is null end
      and (p_feed <> 'local' or p.civilization_id = v_civ)
      and (p_feed <> 'following' or p.author_id = v or exists (select 1 from public.follows f where f.follower_id = v and
        ((f.target_kind = 'person' and f.target_id = p.author_id) or (f.target_kind = 'civilization' and f.target_id = p.civilization_id))))
    order by p.created_at desc limit case when p_feed in ('for_you','discover') then 1000 end
  ), candidates as (
    select p, p.id, p.author_id, p.civilization_id, p.kind, p.reply_count, p.reaction_count, p.repost_count, s.user_id as sharer,
      greatest(p.created_at, s.created_at) as at,
      exists (select 1 from public.follows f where f.follower_id = v and
        ((f.target_kind = 'person' and f.target_id = p.author_id) or (f.target_kind = 'civilization' and f.target_id = p.civilization_id))) as followed
    from public.posts p left join shared s on s.post_id = p.id
    where p.id in (select id from recent union select post_id from shared)
      and p.deleted_at is null and p.hidden_at is null and not public.blocked_with(p.author_id)
  ), ranked as (
    -- Recency dominates: ten times the engagement is worth about twelve hours. Weights do not
    -- depend on the current time, so a cursor stays valid between pages.
    select c.*, round((extract(epoch from c.at) + case when p_feed in ('for_you','discover') then
        43200 * log(1 + c.reaction_count + 2 * c.reply_count + 2 * c.repost_count)
        + case when c.followed and p_feed = 'for_you' then 21600 else 0 end
        + case when c.kind = 'system' then -10800 else 0 end
        + case when p_feed = 'discover' and a.created_at > c.at - interval '7 days' then 14400 else 0 end
      else 0 end)::numeric, 6) as s
    from candidates c left join public.profiles a on a.id = c.author_id
    where p_feed <> 'discover' or (not c.followed and c.author_id is distinct from v and c.civilization_id is distinct from v_civ)
  ), page as (
    select * from ranked where p_cursor is null or (s, id) < ((p_cursor->>'s')::numeric, (p_cursor->>'id')::uuid)
    order by s desc, id desc limit v_n)
  select coalesce(jsonb_agg(sim.post_json(page.p, v) || jsonb_build_object('reposted_by',
      (select sim.person_json(x) from public.profiles x where x.id = page.sharer)) order by s desc, id desc), '[]'),
    (select jsonb_build_object('s', s, 'id', id) from page order by s, id limit 1)
  into v_items, v_last from page;
  return jsonb_build_object('items', v_items, 'cursor', case when jsonb_array_length(v_items) = v_n then v_last end);
end $$;

-- A person's page also lists what they reposted.
create or replace function public.get_posts(p_author uuid default null, p_civilization uuid default null, p_tag text default null,
  p_before timestamptz default null, p_limit int default 20) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player();
begin
  return (select coalesce(jsonb_agg(sim.post_json(q.p, v) || jsonb_build_object('reposted_by',
      (select sim.person_json(x) from public.profiles x where x.id = q.sharer)) order by q.at desc), '[]') from (
    select p, r.user_id as sharer, coalesce(r.created_at, p.created_at) as at
    from public.posts p left join public.reposts r on r.post_id = p.id and r.user_id = p_author
    where p.deleted_at is null and p.hidden_at is null and not public.blocked_with(p.author_id)
      and (p_author is null or p.author_id = p_author or r.user_id is not null)
      and (p_civilization is null or p.civilization_id = p_civilization)
      and (p_tag is null or exists (select 1 from public.post_tags t where t.post_id = p.id and t.tag = lower(p_tag)))
      and (p_before is null or coalesce(r.created_at, p.created_at) < p_before)
    order by at desc limit least(greatest(p_limit, 1), 50)) q);
end $$;

create function public.get_explore() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player();
begin
  return jsonb_build_object(
    'tags', (select coalesce(jsonb_agg(jsonb_build_object('tag', x.tag, 'posts', x.posts) order by x.people desc, x.posts desc, x.tag), '[]') from (
      select t.tag, count(*) as posts, count(distinct p.author_id) as people from public.post_tags t join public.posts p on p.id = t.post_id
      where p.created_at > now() - interval '7 days' and p.deleted_at is null and p.hidden_at is null and not public.blocked_with(p.author_id)
      group by t.tag order by people desc, posts desc, t.tag limit 8) x),
    'people', (select coalesce(jsonb_agg(sim.person_json(x) order by x.follower_count desc, x.created_at desc), '[]') from (
      select * from public.profiles p where p.id <> v and not public.blocked_with(p.id)
        and not exists (select 1 from public.follows f where f.follower_id = v and f.target_kind = 'person' and f.target_id = p.id)
      order by p.follower_count desc, p.created_at desc limit 6) x),
    'civilizations', (select coalesce(jsonb_agg(sim.civilization_card(x.id) order by x.rank, x.founded_at desc), '[]') from (
      select c.id, c.founded_at, case when c.founder_id = v then 0 when exists (select 1 from public.follows f where f.follower_id = v
          and f.target_kind = 'civilization' and f.target_id = c.id) then 1 else 2 end as rank
      from public.civilizations c where c.founder_id is not null and not public.blocked_with(c.founder_id)
      order by rank, c.founded_at desc limit 14) x));
end $$;

revoke all on function sim.count_reposts(), sim.quoted_json(uuid), public.set_repost(uuid, boolean), public.get_explore() from public, anon, authenticated;
grant execute on function public.set_repost(uuid, boolean), public.get_explore() to authenticated;
