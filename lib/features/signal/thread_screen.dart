import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import 'post_tile.dart';
import 'signal_controller.dart';

class ThreadScreen extends ConsumerWidget {
  const ThreadScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thread = ref.watch(threadProvider(id));
    final t = thread.value;
    final post = ref.watch(postCacheProvider.select((c) => c[id]));
    final cache = ref.watch(postCacheProvider);
    if (t == null && thread.hasError) return Scaffold(appBar: AppBar(), body: MessageView.error(thread.error!, onRetry: () => ref.invalidate(threadProvider(id))));

    // Indent by reply depth, up to a point that still leaves room to read.
    int depth(String reply) {
      var d = 0;
      var at = cache[reply]?.parentId;
      while (at != null && at != id && d < 3) {
        d++;
        at = cache[at]?.parentId;
      }
      return d;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Post')),
      body: ContentWidth(
        child: Column(children: [
          Expanded(
            child: ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: [
              if (t?.parent != null) ...[PostTile(t!.parent!), const Divider()],
              PostTile(id, focused: true),
              const Divider(),
              if (t == null)
                const Padding(padding: EdgeInsets.all(Space.xxl), child: LoadingView())
              else if (t.replies.isEmpty)
                Padding(padding: const EdgeInsets.all(Space.xl), child: Text('No replies yet.', textAlign: TextAlign.center, style: Type.small))
              else
                for (final r in _ordered(t.replies, cache)) ...[Padding(padding: EdgeInsets.only(left: depth(r) * 20.0), child: PostTile(r)), const Divider()],
              const SizedBox(height: Space.xl),
            ]),
          ),
          if (post != null && !post.removed) _ReplyBar(post),
        ]),
      ),
    );
  }

  /// Places each reply directly beneath the one it answers.
  List<String> _ordered(List<String> replies, Map<String, Post> cache) {
    final children = <String?, List<String>>{};
    final known = replies.toSet();
    for (final r in replies) {
      final p = cache[r]?.parentId;
      children.putIfAbsent(known.contains(p) ? p : null, () => []).add(r);
    }
    final out = <String>[];
    void walk(String? at) {
      for (final r in children[at] ?? const <String>[]) {
        out.add(r);
        walk(r);
      }
    }

    walk(null);
    return out;
  }
}

/// Replying happens in place, above the keyboard.
class _ReplyBar extends ConsumerStatefulWidget {
  const _ReplyBar(this.post);
  final Post post;
  @override
  ConsumerState<_ReplyBar> createState() => _ReplyBarState();
}

class _ReplyBarState extends ConsumerState<_ReplyBar> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  String _key = newRequestKey();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final ok = await attempt(context, () => ref.read(signalActionsProvider).publish(_text.text.trim(), key: _key, parent: widget.post.id));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _key = newRequestKey();
      _text.clear();
      _focus.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value?.profile;
    final n = _text.text.trim().characters.length;
    return DecoratedBox(
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Tone.line, width: 0.5))),
      child: Padding(
        padding: EdgeInsets.fromLTRB(Space.page, 7, Space.m, 7 + MediaQuery.paddingOf(context).bottom),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (me != null) Padding(padding: const EdgeInsets.only(bottom: 6, right: 10), child: Avatar(seed: me.avatarSeed, name: me.displayName, size: 28)),
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              keyboardAppearance: Brightness.dark,
              style: Type.body,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Tone.raised,
                hintText: 'Post your reply',
                hintStyle: Type.body.copyWith(color: Tone.textFaint),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
              ),
            ),
          ),
          if (n > 0) Padding(padding: const EdgeInsets.only(left: Space.s), child: SizedBox(height: 40, child: PillButton(n > 500 ? '${500 - n}' : 'Reply', onTap: _busy || n > 500 ? null : _send))),
        ]),
      ),
    );
  }
}
