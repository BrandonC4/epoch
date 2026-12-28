import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import '../civilization/models.dart';
import '../signal/post_tile.dart';
import '../signal/signal_controller.dart';
import '../signal/signal_screen.dart' show PostList;
import '../signal/search_screen.dart' show FollowButton;
import 'cover.dart';
import 'history_screen.dart';

class Profile {
  Profile.fromJson(Json j)
      : person = Person.fromJson(j),
        biography = j['biography'] as String,
        createdAt = parseTime(j['created_at']),
        followers = j['follower_count'] as int,
        followingCount = j['following_count'] as int,
        posts = j['post_count'] as int,
        mine = j['mine'] as bool,
        following = j['following'] as bool,
        blocked = j['blocked'] as bool,
        wealth = j['wealth'] == null ? null : parseNum(j['wealth']),
        wealthIsPublic = j['wealth_is_public'] as bool,
        civilization = j['civilization'] == null ? null : CivilizationCard.fromJson(j['civilization'] as Json);
  final Person person;
  final String biography;
  final DateTime createdAt;
  final int followers, followingCount, posts;
  final bool mine, following, blocked, wealthIsPublic;
  final double? wealth;
  final CivilizationCard? civilization;
}

final profileProvider = FutureProvider.autoDispose.family<Profile, String>((ref, username) async =>
    Profile.fromJson(await ref.watch(apiProvider).call<Json>('get_profile', {'p_username': username})));

class OwnProfileScreen extends ConsumerWidget {
  const OwnProfileScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).value?.profile;
    return me == null ? const Scaffold(body: LoadingView()) : ProfileScreen(username: me.username, own: true);
  }
}

enum _Tab { posts, replies, history }

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, required this.username, this.own = false});
  final String username;
  final bool own;
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  var _tab = _Tab.posts;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(profileProvider(widget.username));
    final p = async.value;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: widget.own ? Space.page : 0,
        title: Text(widget.own ? '@${widget.username}' : p?.person.displayName ?? '', style: Type.heading),
        actions: [
          if (widget.own) ...[
            IconButton(tooltip: 'Saved posts', icon: const Icon(Icons.bookmark_outline_rounded), onPressed: () => context.push('/saved')),
            IconButton(tooltip: 'Settings', icon: const Icon(Icons.tune_rounded), onPressed: () => context.push('/settings')),
          ],
          if (p != null && !p.mine) IconButton(tooltip: 'More', icon: const Icon(Icons.more_horiz_rounded), onPressed: () => _menu(p)),
        ],
      ),
      body: p == null
          ? async.hasError ? MessageView.error(async.error!, onRetry: () => ref.invalidate(profileProvider(widget.username))) : const LoadingView()
          : RefreshIndicator.adaptive(
              onRefresh: () async {
                ref
                  ..invalidate(postListProvider)
                  ..invalidate(historyProvider);
                await ref.refresh(profileProvider(widget.username).future).then((_) {}, onError: (_) {});
              },
              child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
                SliverToBoxAdapter(child: ContentWidth(child: _Header(p, onFollowed: () => ref.invalidate(profileProvider(widget.username))))),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: PinnedTabs(ContentWidth(
                    child: Segments(options: const {_Tab.posts: 'Posts', _Tab.replies: 'Replies', _Tab.history: 'History'}, value: _tab, onChanged: (v) => setState(() => _tab = v)),
                  )),
                ),
                SliverToBoxAdapter(
                  child: ContentWidth(
                    child: p.blocked
                        ? Padding(padding: const EdgeInsets.all(Space.xl), child: Text('You have blocked this person.', textAlign: TextAlign.center, style: Type.small))
                        : switch (_tab) {
                            _Tab.history => Padding(padding: const EdgeInsets.only(top: Space.l), child: _HistoryTab(p.person.id)),
                            _Tab.posts => PostList((author: p.person.id, civilization: null, tag: null),
                                where: (post, reposted) => reposted || post.parentId == null, empty: p.mine ? 'Your posts will appear here.' : 'No posts yet.'),
                            _Tab.replies => PostList((author: p.person.id, civilization: null, tag: null), where: (post, reposted) => !reposted && post.parentId != null, empty: 'No replies yet.'),
                          },
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: Space.xxl)),
              ]),
            ),
    );
  }

  void _menu(Profile p) => showEpochSheet<void>(
        context,
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MenuRow(p.blocked ? 'Unblock' : 'Block', icon: Icons.block_rounded, () async {
            Navigator.pop(c);
            if (!p.blocked && !await confirm(context, title: 'Block @${p.person.username}?', body: 'You will not see each other\u2019s posts or replies. They are not told.', action: 'Block')) return;
            if (!mounted) return;
            await attempt(context, () => ref.read(signalActionsProvider).block(p.person.id, !p.blocked), success: p.blocked ? 'Unblocked' : 'Blocked');
            ref.invalidate(profileProvider(widget.username));
          }),
          MenuRow('Report', icon: Icons.outlined_flag_rounded, danger: true, () {
            Navigator.pop(c);
            showReport(context, ref, 'person', p.person.id);
          }),
        ]),
      );
}

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab(this.id);
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(historyProvider((kind: 'person', id: id)))) {
        AsyncValue(:final value?) => Timeline(value),
        AsyncValue(:final error?) => MessageView.error(error, onRetry: () => ref.invalidate(historyProvider)),
        _ => const Padding(padding: EdgeInsets.all(Space.xxl), child: LoadingView()),
      };
}

class _Header extends StatelessWidget {
  const _Header(this.p, {required this.onFollowed});
  final Profile p;
  final VoidCallback onFollowed;

  @override
  Widget build(BuildContext context) {
    final c = p.civilization;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ProfileTop(
        cover: PlanetCover(seed: c?.planetSeed, classification: c?.planetClass ?? '', water: c?.planetWater ?? 0),
        portrait: Container(
          padding: const EdgeInsets.all(3),
          decoration: const BoxDecoration(color: Tone.ground, shape: BoxShape.circle),
          child: Avatar(seed: p.person.avatarSeed, name: p.person.displayName, size: 76),
        ),
        actions: [
          if (p.mine)
            PillButton('Edit profile', filled: false, onTap: () => context.push('/settings/profile'))
          else if (!p.blocked)
            FollowButton(kind: 'person', id: p.person.id, following: p.following, onChanged: onFollowed),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.s),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.person.displayName, style: Type.title),
          Text('@${p.person.username}', style: Type.small.copyWith(color: Tone.textFaint)),
          if (p.biography.isNotEmpty) ...[const SizedBox(height: Space.s), Text(p.biography, style: Type.body)],
          const SizedBox(height: Space.s),
          Row(children: [
            const Icon(Icons.calendar_today_outlined, size: 14, color: Tone.textFaint),
            const SizedBox(width: 6),
            Flexible(
              child: Text('Joined ${date(p.createdAt)}${p.wealth == null ? '' : '  \u00b7  ${amount(p.wealth!)} credits${p.mine && !p.wealthIsPublic ? ' (only you)' : ''}'}',
                  style: Type.small.copyWith(color: Tone.textFaint)),
            ),
          ]),
          const SizedBox(height: Space.s),
          Tally([(plain(p.followingCount), 'following'), (plain(p.followers), p.followers == 1 ? 'follower' : 'followers'), (plain(p.posts), p.posts == 1 ? 'post' : 'posts')]),
        ]),
      ),
      if (c != null) ...[const Divider(), CivilizationTile(c)],
    ]);
  }
}
