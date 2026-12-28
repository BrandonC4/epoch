import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../auth/session.dart';
import '../civilization/models.dart';

class Post {
  Post.fromJson(Json j)
      : id = j['id'] as String,
        isSystem = j['kind'] == 'system',
        createdAt = parseTime(j['created_at']),
        removed = j['removed'] as bool,
        body = j['body'] as String,
        author = j['author'] == null ? null : Person.fromJson(j['author'] as Json),
        civilization = j['civilization'] == null ? null : CivilizationCard.fromJson(j['civilization'] as Json),
        eventKind = j['event_kind'] as String?,
        eventPayload = j['event_payload'] as Json,
        parentId = j['parent_id'] as String?,
        attachment = j['attachment'] as Json?,
        replyCount = j['reply_count'] as int,
        reactionCount = j['reaction_count'] as int,
        repostCount = j['repost_count'] as int,
        reposted = j['reposted'] as bool,
        reacted = j['reacted'] as bool,
        bookmarked = j['bookmarked'] as bool,
        mine = j['mine'] as bool;

  Post._(Post p, {bool? reacted, int? reactionCount, bool? reposted, int? repostCount, bool? bookmarked, int? replyCount, bool? removed})
      : id = p.id, isSystem = p.isSystem, createdAt = p.createdAt, removed = removed ?? p.removed, body = p.body, author = p.author,
        civilization = p.civilization, eventKind = p.eventKind, eventPayload = p.eventPayload, parentId = p.parentId, attachment = p.attachment,
        replyCount = replyCount ?? p.replyCount, reactionCount = reactionCount ?? p.reactionCount, reacted = reacted ?? p.reacted,
        repostCount = repostCount ?? p.repostCount, reposted = reposted ?? p.reposted, bookmarked = bookmarked ?? p.bookmarked, mine = p.mine;

  final String id, body;
  final bool isSystem, removed, reacted, reposted, bookmarked, mine;
  final DateTime createdAt;
  final Person? author;
  final CivilizationCard? civilization;
  final String? eventKind, parentId;
  final Json eventPayload;
  final Json? attachment;
  final int replyCount, reactionCount, repostCount;

  Post copyWith({bool? reacted, int? reactionCount, bool? reposted, int? repostCount, bool? bookmarked, int? replyCount, bool? removed}) =>
      Post._(this, reacted: reacted, reactionCount: reactionCount, reposted: reposted, repostCount: repostCount, bookmarked: bookmarked, replyCount: replyCount, removed: removed);
}

/// One copy of every loaded post, so a reaction made in a thread also shows in the feed.
class PostCache extends Notifier<Map<String, Post>> {
  @override
  Map<String, Post> build() {
    ref.watch(sessionProvider.select((s) => s.value?.profile?.id));
    return const {};
  }

  List<String> put(Iterable<Post> posts) {
    final list = posts.toList();
    if (list.isNotEmpty) state = {...state, for (final p in list) p.id: p};
    return [for (final p in list) p.id];
  }

  void change(String id, Post Function(Post) f) {
    final p = state[id];
    if (p != null) state = {...state, id: f(p)};
  }
}

final postCacheProvider = NotifierProvider<PostCache, Map<String, Post>>(PostCache.new);

/// Who reposted each post, where a list shows it for that reason.
Map<String, Person> reposters(List<Json> items) => {for (final j in items) if (j['reposted_by'] != null) j['id'] as String: Person.fromJson(j['reposted_by'] as Json)};

class Feed {
  const Feed(this.ids, this.cursor, [this.by = const {}]);
  final List<String> ids;
  final Map<String, Person> by;
  final Json? cursor;
}

class FeedController extends AsyncNotifier<Feed> {
  FeedController(this.name);
  final String name;
  bool _loading = false;

  Future<Feed> _page(Json? cursor) async {
    final j = await ref.read(apiProvider).call<Json>('get_feed', {'p_feed': name, 'p_cursor': cursor});
    final items = parseList(j['items']);
    return Feed(ref.read(postCacheProvider.notifier).put(items.map(Post.fromJson)), j['cursor'] as Json?, reposters(items));
  }

  @override
  Future<Feed> build() {
    ref.watch(sessionProvider.select((s) => s.value?.profile?.id));
    return _page(null);
  }

  Future<void> reload() async {
    final next = await _page(null);
    _waiting = null;
    if (ref.mounted) state = AsyncData(next);
  }

  Feed? _waiting;

  /// Looks for newer posts without moving the reader. Returns how many are waiting.
  Future<int> peek() async {
    final now = state.value;
    if (now == null || _loading) return 0;
    try {
      final next = await _page(null);
      final seen = now.ids.toSet();
      final fresh = next.ids.where((id) => !seen.contains(id)).length;
      _waiting = fresh == 0 ? null : next;
      return fresh;
    } on AppError {
      return 0;
    }
  }

  void showWaiting() {
    if (_waiting != null) state = AsyncData(_waiting!);
    _waiting = null;
  }

  Future<void> more() async {
    final now = state.value;
    if (_loading || now == null || now.cursor == null) return;
    _loading = true;
    try {
      final page = await _page(now.cursor);
      if (!ref.mounted) return;
      final seen = now.ids.toSet();
      state = AsyncData(Feed([...now.ids, for (final id in page.ids) if (!seen.contains(id)) id], page.cursor, {...page.by, ...now.by}));
    } on AppError {
      // Scrolling again retries.
    } finally {
      _loading = false;
    }
  }

  void prepend(String id) {
    final now = state.value;
    if (now != null && !now.ids.contains(id)) state = AsyncData(Feed([id, ...now.ids], now.cursor, now.by));
  }

  void removeWhere(bool Function(Post) test) {
    final now = state.value;
    if (now == null) return;
    final cache = ref.read(postCacheProvider);
    state = AsyncData(Feed([for (final id in now.ids) if (cache[id] == null || !test(cache[id]!)) id], now.cursor, now.by));
  }
}

final feedProvider = AsyncNotifierProvider.family<FeedController, Feed, String>(FeedController.new);

const feedNames = {'for_you': 'For you', 'following': 'Following', 'local': 'Local', 'discover': 'Discover'};

typedef Thread = ({String post, String? parent, List<String> replies});

final threadProvider = FutureProvider.autoDispose.family<Thread, String>((ref, id) async {
  final j = await ref.watch(apiProvider).call<Json>('get_thread', {'p_post': id});
  final cache = ref.read(postCacheProvider.notifier);
  final parent = j['parent'] == null ? null : Post.fromJson(j['parent'] as Json);
  cache.put([Post.fromJson(j['post'] as Json), ?parent]);
  return (post: id, parent: parent?.id, replies: cache.put(parseList(j['replies']).map(Post.fromJson)));
});

typedef PostQuery = ({String? author, String? civilization, String? tag});

final postListProvider = FutureProvider.autoDispose.family<Feed, PostQuery>((ref, q) async {
  final j = await ref.watch(apiProvider).call<List<dynamic>>('get_posts', {'p_author': q.author, 'p_civilization': q.civilization, 'p_tag': q.tag, 'p_limit': 50});
  final items = parseList(j);
  return Feed(ref.read(postCacheProvider.notifier).put(items.map(Post.fromJson)), null, reposters(items));
});

typedef Explore = ({List<({String tag, int posts})> tags, List<Person> people, List<CivilizationCard> civilizations});

final exploreProvider = FutureProvider.autoDispose<Explore>((ref) async {
  final j = await ref.watch(apiProvider).call<Json>('get_explore');
  return (
    tags: [for (final t in parseList(j['tags'])) (tag: t['tag'] as String, posts: t['posts'] as int)],
    people: [for (final p in parseList(j['people'])) Person.fromJson(p)],
    civilizations: [for (final c in parseList(j['civilizations'])) CivilizationCard.fromJson(c)],
  );
});

class SignalActions {
  SignalActions(this._ref);
  final Ref _ref;
  Api get _api => _ref.read(apiProvider);
  PostCache get _cache => _ref.read(postCacheProvider.notifier);

  /// Feeds already loaded, so an action can update them without loading the others.
  List<FeedController> get _loadedFeeds => [
        for (final f in [...feedNames.keys, 'saved'])
          if (_ref.read(feedProvider(f).exists)) _ref.read(feedProvider(f).notifier),
      ];

  Future<void> publish(String body, {required String key, String? parent, String? attachmentKind, String? attachmentRef}) async {
    final j = await _api.command<Json>('create_post',
        {'p_body': body, 'p_parent': parent, 'p_attachment_kind': attachmentKind, 'p_attachment_ref': attachmentRef}, key);
    final post = Post.fromJson(j);
    _cache.put([post]);
    if (parent != null) {
      _cache.change(parent, (p) => p.copyWith(replyCount: p.replyCount + 1));
      _ref.invalidate(threadProvider);
    } else {
      for (final f in _loadedFeeds) {
        if (const {'for_you', 'following', 'local'}.contains(f.name)) f.prepend(post.id);
      }
    }
    _ref.invalidate(postListProvider);
  }

  Future<void> react(Post p) async {
    final on = !p.reacted;
    _cache.change(p.id, (x) => x.copyWith(reacted: on, reactionCount: x.reactionCount + (on ? 1 : -1)));
    try {
      final n = await _api.call<int>('set_reaction', {'p_post': p.id, 'p_on': on});
      _cache.change(p.id, (x) => x.copyWith(reactionCount: n));
    } catch (_) {
      _cache.change(p.id, (x) => x.copyWith(reacted: !on, reactionCount: x.reactionCount + (on ? -1 : 1)));
      rethrow;
    }
  }

  Future<void> repost(Post p) async {
    final on = !p.reposted;
    _cache.change(p.id, (x) => x.copyWith(reposted: on, repostCount: x.repostCount + (on ? 1 : -1)));
    try {
      final n = await _api.call<int>('set_repost', {'p_post': p.id, 'p_on': on});
      _cache.change(p.id, (x) => x.copyWith(repostCount: n));
      _ref.invalidate(postListProvider);
    } catch (_) {
      _cache.change(p.id, (x) => x.copyWith(reposted: !on, repostCount: x.repostCount + (on ? -1 : 1)));
      rethrow;
    }
  }

  Future<void> bookmark(Post p) async {
    _cache.change(p.id, (x) => x.copyWith(bookmarked: !p.bookmarked));
    try {
      await _api.call<void>('set_bookmark', {'p_post': p.id, 'p_on': !p.bookmarked});
    } catch (_) {
      _cache.change(p.id, (x) => x.copyWith(bookmarked: p.bookmarked));
      rethrow;
    }
    _ref.invalidate(feedProvider('saved'));
  }

  Future<void> delete(Post p) async {
    await _api.call<void>('delete_post', {'p_post': p.id});
    for (final f in _loadedFeeds) {
      f.removeWhere((x) => x.id == p.id);
    }
    _cache.change(p.id, (x) => x.copyWith(removed: true));
    if (p.parentId != null) _cache.change(p.parentId!, (x) => x.copyWith(replyCount: x.replyCount - 1));
    _ref
      ..invalidate(postListProvider)
      ..invalidate(threadProvider);
  }

  Future<void> report(String kind, String id, String reason, String detail) =>
      _api.call<void>('report', {'p_subject_kind': kind, 'p_subject': id, 'p_reason': reason, 'p_detail': detail});

  Future<void> block(String userId, bool on) async {
    await _api.call<void>('set_block', {'p_user': userId, 'p_on': on});
    for (final f in _loadedFeeds) {
      f.removeWhere((x) => on && x.author?.id == userId);
    }
    _ref
      ..invalidate(threadProvider)
      ..invalidate(postListProvider);
  }

  Future<void> follow(String kind, String id, bool on) async {
    await _api.call<void>('set_follow', {'p_target_kind': kind, 'p_target': id, 'p_on': on});
    _ref.invalidate(feedProvider('following'));
  }
}

final signalActionsProvider = Provider<SignalActions>(SignalActions.new);
