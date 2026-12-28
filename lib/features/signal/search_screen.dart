import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import '../civilization/models.dart';
import 'post_tile.dart';
import 'signal_controller.dart';

typedef SearchResults = ({List<Person> people, List<CivilizationCard> civilizations, List<String> posts});

final searchProvider = FutureProvider.autoDispose.family<SearchResults, String>((ref, q) async {
  final j = await ref.watch(apiProvider).call<Json>('search_signal', {'p_query': q});
  return (
    people: [for (final p in parseList(j['people'])) Person.fromJson(p)],
    civilizations: [for (final c in parseList(j['civilizations'])) CivilizationCard.fromJson(c)],
    posts: ref.read(postCacheProvider.notifier).put(parseList(j['posts']).map(Post.fromJson)),
  );
});

class PersonTile extends StatelessWidget {
  const PersonTile(this.p, {super.key, this.trailing});
  final Person p;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => TapRow(
        onTap: () => context.push('/person/${p.username}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: 9),
          child: Row(children: [
            Avatar(seed: p.avatarSeed, name: p.displayName),
            const SizedBox(width: Space.m),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.smallStrong.copyWith(fontSize: 15.5)), Text('@${p.username}', style: Type.small)])),
            ?trailing,
          ]),
        ),
      );
}

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});
  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  Timer? _debounce;
  String _q = '';

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          actions: const [SizedBox(width: Space.page)],
          title: SearchField(hint: 'People, civilizations and posts', autofocus: true, onChanged: (v) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), () => mounted ? setState(() => _q = v.trim()) : null);
          }),
        ),
        body: _q.length < 2
            ? const _Explore()
            : switch (ref.watch(searchProvider(_q))) {
                AsyncValue(:final value?) => value.people.isEmpty && value.civilizations.isEmpty && value.posts.isEmpty
                    ? MessageView(title: 'No results', body: 'Nothing matches \u201c$_q\u201d.')
                    : ContentWidth(
                        child: ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: [
                          if (value.people.isNotEmpty) ...[const SectionHeader('People'), for (final p in value.people) PersonTile(p)],
                          if (value.civilizations.isNotEmpty) ...[const SectionHeader('Civilizations'), for (final c in value.civilizations) CivilizationTile(c)],
                          if (value.posts.isNotEmpty) ...[const SectionHeader('Posts'), for (final id in value.posts) ...[PostTile(id), const Divider()]],
                        ]),
                      ),
                AsyncValue(:final error?) => MessageView.error(error, onRetry: () => ref.invalidate(searchProvider(_q))),
                _ => const LoadingView(),
              },
      );
}

class SearchField extends StatelessWidget {
  const SearchField({super.key, required this.hint, required this.onChanged, this.autofocus = false});
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => TextField(
        autofocus: autofocus,
        onChanged: onChanged,
        autocorrect: false,
        textInputAction: TextInputAction.search,
        keyboardAppearance: Brightness.dark,
        style: Type.body,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Tone.raised,
          hintText: hint,
          hintStyle: Type.body.copyWith(color: Tone.textFaint),
          prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Tone.textFaint),
          prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
          contentPadding: const EdgeInsets.symmetric(vertical: 9),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        ),
      );
}

/// Before a search: what is being talked about, and who is here. Every figure is a real count.
class _Explore extends ConsumerWidget {
  const _Explore();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(exploreProvider);
    final x = async.value;
    if (x == null) return async.hasError ? MessageView.error(async.error!, onRetry: () => ref.invalidate(exploreProvider)) : const LoadingView();
    return ContentWidth(
      child: ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: [
        if (x.tags.isNotEmpty) ...[
          const SectionHeader('Trending this week'),
          for (final t in x.tags)
            TapRow(
              onTap: () => context.push('/tag/${t.tag}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: 9),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('#${t.tag}', style: Type.smallStrong.copyWith(fontSize: 15.5)),
                  Text(t.posts == 1 ? '1 post' : '${t.posts} posts', style: Type.caption),
                ]),
              ),
            ),
        ],
        if (x.people.isNotEmpty) ...[const SectionHeader('Who to follow'), for (final p in x.people) PersonTile(p, trailing: FollowButton(kind: 'person', id: p.id, following: false))],
        if (x.civilizations.isNotEmpty) ...[const SectionHeader('Civilizations'), for (final c in x.civilizations) CivilizationTile(c)],
        const SizedBox(height: Space.xl),
      ]),
    );
  }
}

/// Follows at once and puts things back if the server disagrees.
class FollowButton extends ConsumerStatefulWidget {
  const FollowButton({super.key, required this.kind, required this.id, required this.following, this.onChanged});
  final String kind, id;
  final bool following;
  final VoidCallback? onChanged;
  @override
  ConsumerState<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<FollowButton> {
  late bool _on = widget.following;
  bool _busy = false;

  @override
  void didUpdateWidget(FollowButton old) {
    super.didUpdateWidget(old);
    if (!_busy && old.following != widget.following) _on = widget.following;
  }

  Future<void> _tap() async {
    if (_busy) return;
    final to = !_on;
    setState(() => (_on = to, _busy = true));
    final ok = await attempt(context, () => ref.read(signalActionsProvider).follow(widget.kind, widget.id, to));
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _on = !to;
    });
    if (ok) widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) => PillButton(_on ? 'Following' : 'Follow', filled: !_on, onTap: _tap);
}
