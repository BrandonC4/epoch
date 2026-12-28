-- Signal: posts, replies, reactions, follows, blocks, feeds, search, profiles and moderation.

create table public.posts (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('player','system')),
  author_id uuid references public.profiles on delete set null,
  civilization_id uuid references public.civilizations on delete set null,
  body text not null default '' check (char_length(body) <= 500),
  event_kind text,
  event_payload jsonb not null default '{}',
  attachment_kind text check (attachment_kind in ('civilization','technology')),
  attachment_ref text,
  parent_id uuid references public.posts,
  root_id uuid references public.posts,
  reply_count integer not null default 0 check (reply_count >= 0),
  reaction_count integer not null default 0 check (reaction_count >= 0),
  created_at timestamptz not null default clock_timestamp(),
  deleted_at timestamptz,
  hidden_at timestamptz,
  check (kind = 'system' or parent_id is null or root_id is not null),
  check ((attachment_kind is null) = (attachment_ref is null)),
  check (kind = 'player' or event_kind is not null)
);
create index posts_timeline_idx on public.posts (created_at desc, id desc) where parent_id is null;
create index posts_author_idx on public.posts (author_id, created_at desc);
create index posts_civilization_idx on public.posts (civilization_id, created_at desc);
create index posts_root_idx on public.posts (root_id, created_at);

create table public.post_tags (
  tag text not null,
  post_id uuid not null references public.posts on delete cascade,
  primary key (tag, post_id)
);
create table public.reactions (
  post_id uuid not null references public.posts on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
create index reactions_user_idx on public.reactions (user_id);
create table public.bookmarks (
  user_id uuid not null references public.profiles on delete cascade,
  post_id uuid not null references public.posts on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, post_id)
);
create table public.follows (
  follower_id uuid not null references public.profiles on delete cascade,
  target_kind text not null check (target_kind in ('person','civilization')),
  target_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (follower_id, target_kind, target_id),
  check (target_kind <> 'person' or follower_id <> target_id)
);
create index follows_target_idx on public.follows (target_kind, target_id);
create table public.blocks (
  blocker_id uuid not null references public.profiles on delete cascade,
  blocked_id uuid not null references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index blocks_blocked_idx on public.blocks (blocked_id);
create table public.reports (
  id bigint generated always as identity primary key,
  reporter_id uuid references public.profiles on delete set null,
  subject_kind text not null check (subject_kind in ('post','person','civilization')),
  subject_id uuid not null,
  reason text not null check (reason in ('harassment','hate','sexual','violence','spam','impersonation','other')),
  detail text not null default '' check (char_length(detail) <= 500),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  unique (reporter_id, subject_kind, subject_id)
);
create index reports_open_idx on public.reports (created_at) where resolved_at is null;
create table sim.moderation_log (
  id bigint generated always as identity primary key,
  moderator_id uuid,
  action text not null,
  subject_kind text not null,
  subject_id uuid not null,
  note text not null,
  created_at timestamptz not null default now()
);

create function public.blocked_with(p_other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_other is not null and exists (select 1 from public.blocks
    where (blocker_id = auth.uid() and blocked_id = p_other) or (blocker_id = p_other and blocked_id = auth.uid()))
$$;
grant execute on function public.blocked_with(uuid) to authenticated;

do $$ declare t text; begin
  foreach t in array array['posts','post_tags','reactions','bookmarks','follows','blocks','reports'] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;
-- Reactions, tags and removed bodies are only reachable through the RPCs below.
grant select on public.posts, public.bookmarks, public.follows, public.blocks, public.reports to authenticated;
create policy "visible posts" on public.posts for select to authenticated
  using (deleted_at is null and hidden_at is null and not public.blocked_with(author_id));
create policy "own bookmarks" on public.bookmarks for select to authenticated using (user_id = (select auth.uid()));
create policy "own follows" on public.follows for select to authenticated using (follower_id = (select auth.uid()));
create policy "own blocks" on public.blocks for select to authenticated using (blocker_id = (select auth.uid()));
create policy "own reports" on public.reports for select to authenticated using (reporter_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Automated publications
-- ---------------------------------------------------------------------------
create or replace function sim.publish_event(p_civ uuid, p_kind text, p_payload jsonb, p_at timestamptz) returns void
language sql set search_path = '' as $$
  insert into public.posts (kind, civilization_id, event_kind, event_payload, created_at)
  values ('system', p_civ, p_kind, p_payload, p_at)
$$;

create function sim.announce_founding() returns trigger
language plpgsql set search_path = '' as $$
begin
  perform sim.publish_event(new.id, 'civilization.founded', '{}', new.founded_at);
  return new;
end $$;
create trigger civilization_founding_is_published after insert on public.civilizations
  for each row execute function sim.announce_founding();

-- ---------------------------------------------------------------------------
-- Post shape
-- ---------------------------------------------------------------------------
create function sim.post_json(p public.posts, p_viewer uuid) returns jsonb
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
        from public.technologies t where t.key = p.attachment_ref) end end,
    'reply_count', p.reply_count, 'reaction_count', p.reaction_count,
    'reacted', exists (select 1 from public.reactions r where r.post_id = p.id and r.user_id = p_viewer),
    'bookmarked', exists (select 1 from public.bookmarks b where b.post_id = p.id and b.user_id = p_viewer),
    'mine', p.author_id is not distinct from p_viewer and p.author_id is not null)
$$;

-- ---------------------------------------------------------------------------
-- Publishing
-- ---------------------------------------------------------------------------
create function public.create_post(p_body text, p_request uuid, p_parent uuid default null,
  p_attachment_kind text default null, p_attachment_ref text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_parent public.posts; v_post public.posts; v_civ uuid; m record;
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
  for m in select distinct p.id from regexp_matches(p_body, '@([a-z][a-z0-9_]{2,19})', 'g') x join public.profiles p on p.username = x[1]
    where p.id is distinct from v_parent.author_id and not public.blocked_with(p.id) limit 10 loop
    perform sim.notify(m.id, 'social', 'social.mention', jsonb_build_object('post_id', v_post.id, 'excerpt', left(p_body, 120)), v, now());
  end loop;
  return sim.post_json(v_post, v);
end $$;

create function public.delete_post(p_post uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_user(); v_parent uuid;
begin
  update public.posts set deleted_at = now(), body = '', attachment_kind = null, attachment_ref = null
    where id = p_post and author_id = v and deleted_at is null returning parent_id into v_parent;
  if not found then perform sim.fail('NOT_FOUND', 'That post is no longer available.'); end if;
  delete from public.post_tags where post_id = p_post;
  if v_parent is not null then update public.posts set reply_count = greatest(reply_count - 1, 0) where id = v_parent; end if;
end $$;

create function public.set_reaction(p_post uuid, p_on boolean) returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_post public.posts; v_count int;
begin
  perform sim.throttle(v, 'reaction', 300, interval '1 hour');
  select * into v_post from public.posts where id = p_post and deleted_at is null and hidden_at is null for update;
  if not found or public.blocked_with(v_post.author_id) then perform sim.fail('NOT_FOUND', 'That post is no longer available.'); end if;
  if p_on then insert into public.reactions (post_id, user_id) values (p_post, v) on conflict do nothing;
  else delete from public.reactions where post_id = p_post and user_id = v; end if;
  if found then
    update public.posts set reaction_count = reaction_count + case when p_on then 1 else -1 end where id = p_post;
    if p_on and not exists (select 1 from public.notifications where user_id = v_post.author_id and actor_id = v
        and kind = 'social.reaction' and payload->>'post_id' = p_post::text) then
      perform sim.notify(v_post.author_id, 'social', 'social.reaction', jsonb_build_object('post_id', p_post, 'excerpt', left(v_post.body, 120)), v, now());
    end if;
  end if;
  select reaction_count into v_count from public.posts where id = p_post;
  return v_count;
end $$;

create function public.set_bookmark(p_post uuid, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player();
begin
  if p_on then insert into public.bookmarks (user_id, post_id) select v, id from public.posts where id = p_post on conflict do nothing;
  else delete from public.bookmarks where user_id = v and post_id = p_post; end if;
end $$;

create function public.set_follow(p_target_kind text, p_target uuid, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_changed boolean;
begin
  perform sim.throttle(v, 'follow', 120, interval '1 hour');
  if p_on then
    if p_target_kind = 'person' and (p_target = v or public.blocked_with(p_target) or not exists (select 1 from public.profiles where id = p_target))
      or p_target_kind = 'civilization' and not exists (select 1 from public.civilizations where id = p_target)
      or coalesce(p_target_kind, '') not in ('person','civilization') then
      perform sim.fail('NOT_FOUND', 'You cannot follow that.');
    end if;
    insert into public.follows (follower_id, target_kind, target_id) values (v, p_target_kind, p_target) on conflict do nothing;
  else delete from public.follows where follower_id = v and target_kind = p_target_kind and target_id = p_target; end if;
  v_changed := found;
  if v_changed and p_target_kind = 'person' then
    update public.profiles set follower_count = greatest(follower_count + case when p_on then 1 else -1 end, 0) where id = p_target;
    update public.profiles set following_count = greatest(following_count + case when p_on then 1 else -1 end, 0) where id = v;
    if p_on then perform sim.notify(p_target, 'social', 'social.follow', '{}', v, now()); end if;
  end if;
end $$;

create function public.set_block(p_user uuid, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player();
begin
  if p_on then
    if p_user = v or not exists (select 1 from public.profiles where id = p_user) then perform sim.fail('NOT_FOUND', 'You cannot block that account.'); end if;
    insert into public.blocks (blocker_id, blocked_id) values (v, p_user) on conflict do nothing;
    if exists (select 1 from public.follows where follower_id = v and target_kind = 'person' and target_id = p_user) then
      perform public.set_follow('person', p_user, false); end if;
    delete from public.follows where follower_id = p_user and target_kind = 'person' and target_id = v;
    if found then
      update public.profiles set follower_count = greatest(follower_count - 1, 0) where id = v;
      update public.profiles set following_count = greatest(following_count - 1, 0) where id = p_user;
    end if;
    delete from public.notifications where user_id = v and actor_id = p_user;
  else delete from public.blocks where blocker_id = v and blocked_id = p_user; end if;
end $$;

create function public.report(p_subject_kind text, p_subject uuid, p_reason text, p_detail text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_user();
begin
  perform sim.throttle(v, 'report', 30, interval '1 day');
  insert into public.reports (reporter_id, subject_kind, subject_id, reason, detail)
  values (v, p_subject_kind, p_subject, p_reason, left(btrim(coalesce(p_detail, '')), 500)) on conflict do nothing;
  if p_subject_kind = 'post' and (select count(*) from public.reports where subject_kind = 'post' and subject_id = p_subject and resolved_at is null)
      >= sim.cfg('report_threshold') then
    update public.posts set hidden_at = now() where id = p_subject and hidden_at is null and kind = 'player';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------
-- p_cursor is opaque to the client: {"s": sort value, "id": last id}
create function public.get_feed(p_feed text, p_cursor jsonb default null, p_limit int default 20) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_civ uuid; v_items jsonb; v_last jsonb; v_n int := least(greatest(p_limit, 1), 50);
begin
  if coalesce(p_feed, '') not in ('for_you','following','local','discover','saved') then perform sim.fail('INVALID_INPUT', 'That feed does not exist.'); end if;
  select id into v_civ from public.civilizations where founder_id = v;
  with candidates as (
    select p, p.id, p.author_id, p.civilization_id, p.kind, p.created_at, p.reply_count, p.reaction_count,
      exists (select 1 from public.follows f where f.follower_id = v and
        ((f.target_kind = 'person' and f.target_id = p.author_id) or (f.target_kind = 'civilization' and f.target_id = p.civilization_id))) as followed
    from public.posts p
    where p.deleted_at is null and p.hidden_at is null and not public.blocked_with(p.author_id)
      and case p_feed when 'saved' then exists (select 1 from public.bookmarks b where b.user_id = v and b.post_id = p.id) else p.parent_id is null end
      and (p_feed <> 'local' or p.civilization_id = v_civ)
      and (p_feed <> 'following' or p.author_id = v or exists (select 1 from public.follows f where f.follower_id = v and
        ((f.target_kind = 'person' and f.target_id = p.author_id) or (f.target_kind = 'civilization' and f.target_id = p.civilization_id))))
    order by p.created_at desc limit case when p_feed in ('for_you','discover') then 1000 end
  ), ranked as (
    -- Recency dominates: ten times the engagement is worth about twelve hours. Weights do not
    -- depend on the current time, so a cursor stays valid between pages.
    select c.*, round((extract(epoch from c.created_at) + case when p_feed in ('for_you','discover') then
        43200 * log(1 + c.reaction_count + 2 * c.reply_count)
        + case when c.followed and p_feed = 'for_you' then 21600 else 0 end
        + case when c.kind = 'system' then -10800 else 0 end
        + case when p_feed = 'discover' and a.created_at > c.created_at - interval '7 days' then 14400 else 0 end
      else 0 end)::numeric, 6) as s
    from candidates c left join public.profiles a on a.id = c.author_id
    where p_feed <> 'discover' or (not c.followed and c.author_id is distinct from v and c.civilization_id is distinct from v_civ)
  ), page as (
    select * from ranked where p_cursor is null or (s, id) < ((p_cursor->>'s')::numeric, (p_cursor->>'id')::uuid)
    order by s desc, id desc limit v_n)
  select coalesce(jsonb_agg(sim.post_json(page.p, v) order by s desc, id desc), '[]'),
    (select jsonb_build_object('s', s, 'id', id) from page order by s, id limit 1)
  into v_items, v_last from page;
  return jsonb_build_object('items', v_items, 'cursor', case when jsonb_array_length(v_items) = v_n then v_last end);
end $$;

create function public.get_thread(p_post uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_post public.posts;
begin
  select * into v_post from public.posts where id = p_post;
  if not found or public.blocked_with(v_post.author_id) then perform sim.fail('NOT_FOUND', 'That post is no longer available.'); end if;
  return jsonb_build_object('post', sim.post_json(v_post, v),
    'parent', (select sim.post_json(p, v) from public.posts p where p.id = v_post.parent_id and not public.blocked_with(p.author_id)),
    'replies', (select coalesce(jsonb_agg(sim.post_json(q, v) order by q.created_at), '[]') from (
      select * from public.posts p where p.root_id = coalesce(v_post.root_id, v_post.id) and p.id <> v_post.id
        and p.created_at >= v_post.created_at and not public.blocked_with(p.author_id)
        and (p.reply_count > 0 or (p.deleted_at is null and p.hidden_at is null))
      order by p.created_at limit 200) q));
end $$;

create function public.get_posts(p_author uuid default null, p_civilization uuid default null, p_tag text default null,
  p_before timestamptz default null, p_limit int default 20) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player();
begin
  return (select coalesce(jsonb_agg(sim.post_json(q, v) order by q.created_at desc), '[]') from (
    select * from public.posts p where p.deleted_at is null and p.hidden_at is null and not public.blocked_with(p.author_id)
      and (p_author is null or p.author_id = p_author)
      and (p_civilization is null or p.civilization_id = p_civilization)
      and (p_tag is null or exists (select 1 from public.post_tags t where t.post_id = p.id and t.tag = lower(p_tag)))
      and (p_before is null or p.created_at < p_before)
    order by p.created_at desc limit least(greatest(p_limit, 1), 50)) q);
end $$;

create function public.search_signal(p_query text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player(); q text := lower(btrim(coalesce(p_query, '')));
begin
  if char_length(q) < 2 then return '{"people":[],"civilizations":[],"posts":[]}'; end if;
  return jsonb_build_object(
    'people', (select coalesce(jsonb_agg(sim.person_json(x)), '[]') from (select * from public.profiles p
      where position(ltrim(q, '@') in lower(p.username || ' ' || p.display_name)) > 0 and not public.blocked_with(p.id)
      order by p.follower_count desc, p.username limit 10) x),
    'civilizations', (select coalesce(jsonb_agg(sim.civilization_card(x.id)), '[]') from (select id from public.civilizations
      where position(q in lower(name)) > 0 order by name limit 10) x),
    'posts', (select coalesce(jsonb_agg(sim.post_json(x, v) order by x.created_at desc), '[]') from (select * from public.posts p
      where p.kind = 'player' and p.deleted_at is null and p.hidden_at is null and not public.blocked_with(p.author_id) and position(q in lower(p.body)) > 0
      order by p.created_at desc limit 20) x));
end $$;

create function public.get_profile(p_username text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player(); p public.profiles; s public.player_settings;
begin
  select * into p from public.profiles where username = p_username;
  if not found or exists (select 1 from public.blocks where blocker_id = p.id and blocked_id = v) then
    perform sim.fail('NOT_FOUND', 'That profile is not available.');
  end if;
  select * into s from public.player_settings where user_id = p.id;
  return sim.person_json(p) || jsonb_build_object('biography', p.biography, 'created_at', p.created_at,
    'follower_count', p.follower_count, 'following_count', p.following_count, 'mine', p.id = v,
    'post_count', (select count(*) from public.posts where author_id = p.id and deleted_at is null and hidden_at is null),
    'wealth', case when p.id = v or s.show_wealth then (select floor(credits) from public.personal_accounts where user_id = p.id) end,
    'wealth_is_public', s.show_wealth,
    'following', exists (select 1 from public.follows where follower_id = v and target_kind = 'person' and target_id = p.id),
    'blocked', exists (select 1 from public.blocks where blocker_id = v and blocked_id = p.id),
    'civilization', (select sim.civilization_card(id) from public.civilizations where founder_id = p.id));
end $$;

create function public.get_civilization(p_civilization uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := sim.require_player(); c public.civilizations;
begin
  select * into c from public.civilizations where id = p_civilization;
  if not found then perform sim.fail('NOT_FOUND', 'That civilization is not on record.'); end if;
  return sim.civilization_card(c.id) || jsonb_build_object('declaration', c.declaration,
    'planet', sim.planet_json(c.planet_id),
    'founder', (select sim.person_json(p) from public.profiles p where p.id = c.founder_id and not public.blocked_with(p.id)),
    'mine', c.founder_id is not distinct from v,
    'as_of', (select reconciled_at from public.civilization_state where civilization_id = c.id),
    'technologies', (select count(*) from public.research_projects where civilization_id = c.id and completed_at is not null),
    'firsts', (select count(*) from public.universe_firsts where civilization_id = c.id),
    'followers', (select count(*) from public.follows where target_kind = 'civilization' and target_id = c.id),
    'following', exists (select 1 from public.follows where follower_id = v and target_kind = 'civilization' and target_id = c.id));
end $$;

create function public.update_profile(p_display_name text, p_biography text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_player(); v_name text;
begin
  p_display_name := btrim(coalesce(p_display_name, '')); p_biography := btrim(coalesce(p_biography, ''));
  if char_length(p_display_name) not between 1 and 40 then perform sim.fail('INVALID_INPUT', 'Display names are 1 to 40 characters.'); end if;
  if char_length(p_biography) > 280 then perform sim.fail('INVALID_INPUT', 'Biographies are at most 280 characters.'); end if;
  perform sim.assert_clean(p_display_name); perform sim.assert_clean(p_biography);
  update public.profiles set display_name = p_display_name, biography = p_biography where id = v returning username into v_name;
  return public.get_profile(v_name);
end $$;

create function public.get_blocked() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(sim.person_json(p) order by b.created_at desc), '[]') from public.blocks b
  join public.profiles p on p.id = b.blocked_id where b.blocker_id = (select auth.uid())
$$;

-- ---------------------------------------------------------------------------
-- Account deletion. The civilization remains as a dormant public record without its founder.
-- ---------------------------------------------------------------------------
create function sim.scrub_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.posts p set reply_count = greatest(p.reply_count - x.n, 0) from (
    select parent_id, count(*) n from public.posts where author_id = old.id and deleted_at is null and parent_id is not null group by 1) x where p.id = x.parent_id;
  delete from public.post_tags where post_id in (select id from public.posts where author_id = old.id);
  update public.posts set body = '', attachment_kind = null, attachment_ref = null, deleted_at = coalesce(deleted_at, now()) where author_id = old.id;
  update public.posts p set reaction_count = greatest(p.reaction_count - 1, 0) from public.reactions r where r.user_id = old.id and r.post_id = p.id;
  update public.profiles p set follower_count = greatest(p.follower_count - 1, 0) from public.follows f
    where f.follower_id = old.id and f.target_kind = 'person' and f.target_id = p.id;
  update public.profiles p set following_count = greatest(p.following_count - 1, 0) from public.follows f
    where f.target_kind = 'person' and f.target_id = old.id and f.follower_id = p.id;
  delete from public.follows where target_kind = 'person' and target_id = old.id;
  update public.civilizations set declaration = '' where founder_id = old.id;
  delete from public.chronicle where subject_kind = 'person' and subject_id = old.id;
  return old;
end $$;
create trigger profile_is_scrubbed before delete on public.profiles for each row execute function sim.scrub_profile();

create function public.delete_account(p_username text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_user();
begin
  if exists (select 1 from public.profiles where id = v and username is distinct from p_username) then
    perform sim.fail('INVALID_INPUT', 'Enter your username exactly to confirm.');
  end if;
  delete from auth.users where id = v;
end $$;

-- ---------------------------------------------------------------------------
-- Moderation (staff only; every action is logged)
-- ---------------------------------------------------------------------------
create function sim.require_staff() returns uuid
language plpgsql stable set search_path = '' as $$
declare v uuid := sim.require_user();
begin
  if not exists (select 1 from sim.staff where user_id = v) then perform sim.fail('FORBIDDEN', 'This is restricted to moderators.'); end if;
  return v;
end $$;

create function public.mod_queue(p_limit int default 50) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform sim.require_staff();
  return (select coalesce(jsonb_agg(to_jsonb(q)), '[]') from (
    select r.subject_kind, r.subject_id, count(*) as reports, min(r.created_at) as first_reported, array_agg(distinct r.reason) as reasons,
      (select jsonb_build_object('body', p.body, 'author_id', p.author_id, 'hidden', p.hidden_at is not null) from public.posts p where r.subject_kind = 'post' and p.id = r.subject_id) as post
    from public.reports r where r.resolved_at is null group by 1, 2 order by count(*) desc, min(r.created_at) limit least(greatest(p_limit, 1), 200)) q);
end $$;

create function public.mod_resolve(p_subject_kind text, p_subject uuid, p_action text, p_note text, p_suspend_days int default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := sim.require_staff(); v_user uuid;
begin
  if coalesce(p_action, '') not in ('dismiss','remove','suspend') or btrim(coalesce(p_note, '')) = '' then
    perform sim.fail('INVALID_INPUT', 'Choose an action and record a note.');
  end if;
  if p_subject_kind = 'post' then
    select author_id into v_user from public.posts where id = p_subject;
    update public.posts set hidden_at = case p_action when 'dismiss' then null else coalesce(hidden_at, now()) end where id = p_subject;
  elsif p_subject_kind = 'person' then v_user := p_subject;
  elsif p_subject_kind = 'civilization' then
    select founder_id into v_user from public.civilizations where id = p_subject;
    if p_action <> 'dismiss' then
      update public.civilizations set declaration = '', name = 'Civilization ' || left(id::text, 8) where id = p_subject;
    end if;
  end if;
  if p_action = 'suspend' and v_user is not null then
    insert into sim.suspensions values (v_user, now() + make_interval(days => coalesce(p_suspend_days, 7)), p_note)
      on conflict (user_id) do update set until = excluded.until, reason = excluded.reason;
  end if;
  update public.reports set resolved_at = now() where subject_kind = p_subject_kind and subject_id = p_subject and resolved_at is null;
  insert into sim.moderation_log (moderator_id, action, subject_kind, subject_id, note) values (v, p_action, p_subject_kind, p_subject, p_note);
end $$;

-- ---------------------------------------------------------------------------
-- Execution grants: signed-in users only, listed explicitly
-- ---------------------------------------------------------------------------
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig, n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public','sim') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.nspname = 'public' then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
