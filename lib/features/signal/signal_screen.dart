import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/shell.dart' show tabReselected;
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import '../civilization/home_controller.dart';
import 'post_tile.dart';
import 'signal_controller.dart';

class SignalScreen extends ConsumerStatefulWidget {
  const SignalScreen({super.key});
  @override
  ConsumerState<SignalScreen> createState() => _SignalScreenState();
}

class _SignalScreenState extends ConsumerState<SignalScreen> {
  static const _titleHeight = 44.0, _tabsHeight = 44.0;
  static final _names = feedNames.keys.toList();

  final _pages = PageController();
  final _scrolls = {for (final f in _names) f: ScrollController()};
  final _refresh = {for (final f in _names) f: GlobalKey<RefreshIndicatorState>()};

  /// How much of the title row is showing: it gives way to posts when reading down, and returns when scrolling up.
  final _title = ValueNotifier(1.0);
  Timer? _poll;
  var _feed = _names.first;
  int _waiting = 0;

  @override
  void initState() {
    super.initState();
    tabReselected.addListener(_reselected);
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => _check());
  }

  @override
  void dispose() {
    tabReselected.removeListener(_reselected);
    _poll?.cancel();
    _pages.dispose();
    _title.dispose();
    for (final c in _scrolls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _check() async {
    if (!mounted || !TickerMode.valuesOf(context).enabled || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) return;
    final feed = _feed;
    final n = await ref.read(feedProvider(feed).notifier).peek();
    if (mounted && feed == _feed && n != _waiting) setState(() => _waiting = n);
  }

  void _toTop() {
    final c = _scrolls[_feed]!;
    if (c.hasClients) c.animateTo(0, duration: Motion.of(context, Motion.settle), curve: Motion.curve);
  }

  void _reselected() {
    if (tabReselected.value.$1 != 2) return;
    final c = _scrolls[_feed]!;
    if (c.hasClients && c.offset > 4) {
      _title.value = 1;
      _toTop();
    } else {
      _refresh[_feed]!.currentState?.show();
    }
  }

  void _showWaiting() {
    ref.read(feedProvider(_feed).notifier).showWaiting();
    setState(() => _waiting = 0);
    _title.value = 1;
    _toTop();
  }

  bool _scrolled(ScrollNotification n) {
    if (n is ScrollUpdateNotification && n.metrics.axis == Axis.vertical) {
      final d = n.scrollDelta ?? 0;
      if (n.metrics.pixels <= 0) {
        _title.value = 1;
      } else if (n.metrics.extentAfter > 0) {
        _title.value = (_title.value - d / _titleHeight).clamp(0.0, 1.0);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final inset = top + _titleHeight + _tabsHeight;
    final me = ref.watch(sessionProvider).value?.profile;
    final unread = ref.watch(homeProvider.select((s) => s.value?.unread ?? 0));
    // Tapping the status bar scrolls the feed on screen.
    return PrimaryScrollController(
      controller: _scrolls[_feed]!,
      child: Scaffold(
        floatingActionButton: FloatingActionButton(
          tooltip: 'Write a post',
          elevation: 2,
          highlightElevation: 2,
          shape: const CircleBorder(),
          backgroundColor: Tone.text,
          foregroundColor: Tone.ground,
          onPressed: () => context.push('/compose'),
          child: const Icon(Icons.edit_outlined, size: 23),
        ),
        body: Stack(children: [
          NotificationListener<ScrollNotification>(
            onNotification: _scrolled,
            child: PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() {
                _feed = _names[i];
                _waiting = 0;
                _title.value = 1;
              }),
              children: [for (final f in _names) KeepAlivePage(child: FeedList(f, controller: _scrolls[f], refreshKey: _refresh[f], topInset: inset))],
            ),
          ),
          if (_waiting > 0)
            Positioned(
              top: inset + Space.s,
              left: 0,
              right: 0,
              child: Center(child: PillButton(_waiting == 1 ? '1 new post' : '$_waiting new posts', onTap: _showWaiting)),
            ),
          ValueListenableBuilder(
            valueListenable: _title,
            builder: (_, shown, tabs) => ColoredBox(
              color: Tone.ground,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(height: top),
                ClipRect(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: shown,
                    child: Opacity(
                      opacity: shown,
                      child: SizedBox(
                        height: _titleHeight,
                        child: Stack(alignment: Alignment.center, children: [
                          Semantics(header: true, child: Text('Signal', style: Type.heading)),
                          Row(children: [
                            const SizedBox(width: 6),
                            if (me != null)
                              IconButton(tooltip: 'Your profile', onPressed: () => context.go('/identity'), icon: Avatar(seed: me.avatarSeed, name: me.displayName, size: 28)),
                            const Spacer(),
                            IconButton(tooltip: 'Search', icon: const Icon(Icons.search_rounded, size: 24), onPressed: () => context.push('/search')),
                            IconButton(
                              tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread unread',
                              icon: Badge(isLabelVisible: unread > 0, smallSize: 8, backgroundColor: Tone.attention, child: const Icon(Icons.notifications_none_rounded, size: 24)),
                              onPressed: () => context.push('/notifications'),
                            ),
                          ]),
                        ]),
                      ),
                    ),
                  ),
                ),
                tabs!,
              ]),
            ),
            child: SizedBox(
              height: _tabsHeight,
              child: Segments(
                options: feedNames,
                value: _feed,
                onChanged: (v) => v == _feed ? _toTop() : _pages.animateToPage(_names.indexOf(v), duration: Motion.of(context, const Duration(milliseconds: 240)), curve: Motion.curve),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Keeps a page's scroll position while its neighbours are on screen.
class KeepAlivePage extends StatefulWidget {
  const KeepAlivePage({super.key, required this.child});
  final Widget child;
  @override
  State<KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<KeepAlivePage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// The shape of posts while the first page loads.
class PostSkeleton extends StatelessWidget {
  const PostSkeleton({super.key});
  @override
  Widget build(BuildContext context) {
    Widget bar(double factor) => FractionallySizedBox(
          widthFactor: factor,
          child: Container(height: 11, margin: const EdgeInsets.only(bottom: 9), decoration: BoxDecoration(color: Tone.raised, borderRadius: BorderRadius.circular(4))),
        );
    return Semantics(
      label: 'Loading',
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 6; i++) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, Space.l),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 40, height: 40, decoration: const BoxDecoration(color: Tone.raised, shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Expanded(child: Padding(padding: const EdgeInsets.only(top: 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(0.45), bar(0.95), bar(i.isEven ? 0.7 : 0.5)]))),
            ]),
          ),
          const Divider(),
        ],
      ]),
    );
  }
}

class FeedList extends ConsumerWidget {
  const FeedList(this.feed, {super.key, this.controller, this.refreshKey, this.topInset = 0});
  final String feed;
  final ScrollController? controller;
  final GlobalKey<RefreshIndicatorState>? refreshKey;

  /// Space for a header drawn over the list.
  final double topInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(feedProvider(feed));
    final feedController = ref.read(feedProvider(feed).notifier);
    final data = state.value;
    if (data == null) {
      return Padding(
        padding: EdgeInsets.only(top: topInset),
        child: state.hasError ? MessageView.error(state.error!, onRetry: () => ref.invalidate(feedProvider(feed))) : const SingleChildScrollView(physics: NeverScrollableScrollPhysics(), primary: false, child: PostSkeleton()),
      );
    }
    if (data.ids.isEmpty) return Padding(padding: EdgeInsets.only(top: topInset), child: _empty(context, feedController));
    return RefreshIndicator.adaptive(
      key: refreshKey,
      edgeOffset: topInset,
      onRefresh: () => attempt(context, feedController.reload),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 1200) feedController.more();
          return false;
        },
        child: ListView.separated(
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(top: topInset, bottom: 88),
          itemCount: data.ids.length + (data.cursor == null ? 0 : 1),
          separatorBuilder: (_, _) => const Divider(),
          itemBuilder: (_, i) => i == data.ids.length
              ? const Padding(padding: EdgeInsets.all(Space.xl), child: LoadingView())
              : ContentWidth(key: ValueKey(data.ids[i]), child: PostTile(data.ids[i], repostedBy: data.by[data.ids[i]])),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context, FeedController c) => switch (feed) {
        'following' => MessageView(title: 'You are not following anyone', body: 'Follow a person or civilization and their posts will appear here.', action: 'Search', onAction: () => context.push('/search')),
        'discover' => MessageView(title: 'No one else yet', body: 'Posts from people and civilizations you do not follow will appear here as they join.', action: 'Check again', onAction: () => attempt(context, c.reload)),
        'saved' => const MessageView(title: 'Nothing saved', body: 'Save a post to find it here later. Only you can see this.'),
        _ => MessageView(title: 'Quiet so far', body: 'Be the first to say something.', action: 'Write a post', onAction: () => context.push('/compose')),
      };
}

class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Saved')), body: const FeedList('saved'));
}

/// A plain list of posts for tags, profiles and civilizations.
class PostList extends ConsumerWidget {
  const PostList(this.query, {super.key, required this.empty, this.where});
  final PostQuery query;
  final bool Function(Post post, bool reposted)? where;
  final String empty;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(postListProvider(query));
    final list = async.value;
    if (list == null) return async.hasError ? Padding(padding: const EdgeInsets.all(Space.page), child: MessageView.error(async.error!, onRetry: () => ref.invalidate(postListProvider(query)))) : const PostSkeleton();
    final cache = ref.watch(postCacheProvider);
    final ids = [
      for (final id in list.ids)
        if (cache[id] != null && (where?.call(cache[id]!, list.by.containsKey(id)) ?? true)) id,
    ];
    if (ids.isEmpty) return Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.xl), child: Text(empty, textAlign: TextAlign.center, style: Type.small));
    return Column(children: [for (final id in ids) ...[PostTile(id, repostedBy: list.by[id]), const Divider()]]);
  }
}

class TagScreen extends StatelessWidget {
  const TagScreen({super.key, required this.tag});
  final String tag;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('#$tag')),
        body: SingleChildScrollView(child: ContentWidth(child: PostList((author: null, civilization: null, tag: tag), empty: 'No posts use this tag.'))),
      );
}
