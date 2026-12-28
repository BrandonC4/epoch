import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import '../civilization/home_controller.dart';
import '../civilization/models.dart';
import 'post_tile.dart';
import 'signal_controller.dart';

class ComposeArgs {
  const ComposeArgs({this.replyTo, this.quote});
  final Post? replyTo, quote;
}

class ComposeScreen extends ConsumerStatefulWidget {
  const ComposeScreen({super.key, required this.args});
  final ComposeArgs args;
  @override
  ConsumerState<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends ConsumerState<ComposeScreen> {
  final _text = TextEditingController();
  final _key = newRequestKey();
  ({String kind, String ref, String label})? _attachment;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    setState(() => _busy = true);
    final ok = await attempt(
        context,
        () => ref.read(signalActionsProvider).publish(_text.text.trim(),
            key: _key, parent: widget.args.replyTo?.id, attachmentKind: widget.args.quote != null ? 'post' : _attachment?.kind, attachmentRef: widget.args.quote?.id ?? _attachment?.ref));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.pop();
  }

  void _attach() {
    final s = ref.read(homeProvider).value;
    if (s == null) return;
    final techs = [for (final t in s.technologies) if (t.state == TechState.complete || t.state == TechState.active) t];
    void pick(String kind, String ref, String label, BuildContext c) {
      setState(() => _attachment = (kind: kind, ref: ref, label: label));
      Navigator.pop(c);
    }

    showEpochSheet<void>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Attach', style: Type.title),
        const SizedBox(height: Space.xs),
        Text('Readers see its current state, not a copy.', style: Type.small),
        const SizedBox(height: Space.s),
        MenuRow(s.card.name, () => pick('civilization', s.card.id, s.card.name, c)),
        for (final t in techs) MenuRow('${t.name} research', () => pick('technology', t.key, t.name, c)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value?.profile;
    final reply = widget.args.replyTo, quote = widget.args.quote;
    final n = _text.text.trim().characters.length;
    final can = n > 0 && n <= 500 && !_busy;
    return PopScope(
      canPop: n == 0 || _busy,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        final leave = await confirm(context, title: 'Discard this draft?', body: 'It has not been published.', action: 'Discard', danger: true);
        if (leave && context.mounted) {
          _text.clear();
          WidgetsBinding.instance.addPostFrameCallback((_) => context.mounted ? context.pop() : null);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: 84,
          leading: Align(alignment: Alignment.centerLeft, child: TextAction('Cancel', color: Tone.text, padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: 12), onTap: () => Navigator.maybePop(context))),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: Space.m),
              child: PillButton(_busy ? 'Posting' : reply == null ? 'Post' : 'Reply', onTap: can ? _publish : null),
            ),
          ],
        ),
        body: SafeArea(
          child: ContentWidth(
            child: Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.l), keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: [
                  if (reply != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 50, bottom: 2),
                      child: Text('Replying to ${reply.author == null ? reply.civilization?.name ?? 'a post' : '@${reply.author!.username}'}', style: Type.small),
                    ),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (me != null) Avatar(seed: me.avatarSeed, name: me.displayName),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        autofocus: true,
                        maxLines: null,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardAppearance: Brightness.dark,
                        style: Type.body.copyWith(fontSize: 18),
                        decoration: InputDecoration(isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 9), border: InputBorder.none, hintText: quote != null ? 'Add a comment' : reply == null ? 'What is happening?' : 'Post your reply', hintStyle: Type.body.copyWith(fontSize: 18, color: Tone.textFaint)),
                      ),
                    ),
                  ]),
                  if (quote != null) Padding(padding: const EdgeInsets.only(left: 50), child: QuotePreview(quote)),
                ]),
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.xs),
                child: Row(children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: quote != null
                          ? const SizedBox(height: 44)
                          : _attachment == null
                          ? IconButton(tooltip: 'Attach civilization or research', visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, icon: const Icon(Icons.attach_file_rounded, size: 22, color: Tone.accent), onPressed: _attach)
                          : TextAction('${_attachment!.label} attached. Remove', onTap: () => setState(() => _attachment = null)),
                    ),
                  ),
                  if (n > 0)
                    Semantics(
                      label: '${500 - n} characters left',
                      excludeSemantics: true,
                      child: Row(children: [
                        if (n > 450) Padding(padding: const EdgeInsets.only(right: Space.s), child: Text('${500 - n}', style: Type.caption.copyWith(color: n > 500 ? Tone.loss : Tone.attention))),
                        SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(value: (n / 500).clamp(0, 1), strokeWidth: 2.2, backgroundColor: Tone.line, color: n > 500 ? Tone.loss : n > 450 ? Tone.attention : Tone.accent),
                        ),
                      ]),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
