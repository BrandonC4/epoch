import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
import '../civilization/wording.dart';
import 'compose_screen.dart';
import 'signal_controller.dart';

class PostTile extends ConsumerWidget {
  const PostTile(this.id, {super.key, this.focused = false, this.repostedBy});
  final String id;

  /// The post a thread is about: larger text, full date and counts, not tappable.
  final bool focused;
  final Person? repostedBy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(postCacheProvider.select((c) => c[id]));
    if (p == null) return const SizedBox.shrink();
    if (p.removed) {
      return Padding(padding: const EdgeInsets.all(Space.page), child: Text('This post has been removed.', style: Type.small));
    }
    final face = GestureDetector(
      onTap: () => p.isSystem ? _openCivilization(context, p) : _openAuthor(context, p),
      child: p.isSystem
          ? SizedBox(width: 40, child: p.civilization == null ? null : Emblem(p.civilization!.emblem, size: 40))
          : Avatar(seed: p.author?.avatarSeed ?? 0, name: p.author?.displayName ?? ''),
    );
    final name = p.isSystem ? p.civilization?.name ?? 'A civilization' : p.author?.displayName ?? 'Former resident';
    final handle = p.isSystem ? 'Public record' : '@${p.author?.username ?? ''}';
    final more = Semantics(
      button: true,
      label: 'More',
      excludeSemantics: true,
      child: InkResponse(
        radius: 20,
        onTap: () => _menu(context, ref, p),
        child: const SizedBox(width: 36, height: 22, child: Align(alignment: Alignment.centerRight, child: Icon(Icons.more_horiz_rounded, size: 19, color: Tone.textFaint))),
      ),
    );
    final content = [
      if (p.isSystem) _SystemBody(p) else _Body(p.body, large: focused),
      if (p.attachment != null) _Attachment(p.attachment!),
    ];
    if (focused) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            face,
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => p.isSystem ? _openCivilization(context, p) : _openAuthor(context, p),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.smallStrong.copyWith(fontSize: 15.5)), Text(handle, style: Type.small)]),
              ),
            ),
            more,
          ]),
          const SizedBox(height: 10),
          ...content,
          const SizedBox(height: 10),
          Text(dateTime(p.createdAt), style: Type.small.copyWith(color: Tone.textFaint)),
          if (p.repostCount + p.reactionCount > 0) ...[
            const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider()),
            Text.rich(TextSpan(style: Type.small, children: [
              if (p.repostCount > 0) ...[TextSpan(text: plain(p.repostCount), style: Type.smallStrong), TextSpan(text: p.repostCount == 1 ? ' repost    ' : ' reposts    ')],
              if (p.reactionCount > 0) ...[TextSpan(text: plain(p.reactionCount), style: Type.smallStrong), TextSpan(text: p.reactionCount == 1 ? ' like' : ' likes')],
            ])),
          ],
          const Padding(padding: EdgeInsets.only(top: 10), child: Divider()),
          _Actions(p, large: true),
        ]),
      );
    }
    return InkWell(
      onTap: () => context.push('/post/$id'),
      onLongPress: () {
        HapticFeedback.mediumImpact();
        _menu(context, ref, p);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 10, Space.page, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (repostedBy != null)
            Padding(
              padding: const EdgeInsets.only(left: 24, bottom: 3),
              child: Row(children: [
                const Icon(Icons.repeat_rounded, size: 15, color: Tone.textFaint),
                const SizedBox(width: 11),
                Flexible(
                  child: Text(repostedBy!.id == ref.watch(sessionProvider).value?.profile?.id ? 'You reposted' : '${repostedBy!.displayName} reposted',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.caption.copyWith(fontVariations: const [FontVariation('wght', 600)])),
                ),
              ]),
            ),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            face,
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Row(children: [
                  Flexible(
                    child: GestureDetector(
                      onTap: () => p.isSystem ? _openCivilization(context, p) : _openAuthor(context, p),
                      child: Text.rich(
                        TextSpan(children: [TextSpan(text: name, style: Type.smallStrong.copyWith(fontSize: 15.5)), TextSpan(text: ' $handle', style: Type.small.copyWith(color: Tone.textFaint))]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Text(' \u00b7 ${ago(p.createdAt, DateTime.now().toUtc())}', style: Type.small.copyWith(color: Tone.textFaint)),
                    ]),
                  ),
                  more,
                ]),
                ...content,
                _Actions(p),
              ]),
            ),
          ]),
        ]),
      ),
    );
  }

  static void _openAuthor(BuildContext context, Post p) => p.author == null ? null : context.push('/person/${p.author!.username}');
  static void _openCivilization(BuildContext context, Post p) => p.civilization == null ? null : context.push('/civilization/${p.civilization!.id}');
}

class _SystemBody extends StatelessWidget {
  const _SystemBody(this.p);
  final Post p;
  @override
  Widget build(BuildContext context) {
    final c = p.civilization;
    final text = p.eventKind == 'civilization.founded' && c != null ? 'Founded on ${c.planetDesignation}, a ${c.planetClass} world.' : '${eventText(p.eventKind!, p.eventPayload)}.';
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Text(text, style: Type.body)),
      if (p.eventKind == 'civilization.founded' && c != null) ...[
        const SizedBox(width: Space.m),
        PlanetArt(seed: c.planetSeed, classification: c.planetClass, water: c.planetWater, size: 44),
      ],
    ]);
  }
}

/// Post text with tappable @mentions and #tags.
class _Body extends StatefulWidget {
  const _Body(this.text, {required this.large});
  final String text;
  final bool large;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _taps = <TapGestureRecognizer>[];
  static final _pattern = RegExp(r'@[a-z][a-z0-9_]{2,19}|#[A-Za-z0-9_]{2,40}');

  void _clear() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _pattern.allMatches(widget.text)) {
      spans.add(TextSpan(text: widget.text.substring(at, m.start)));
      final word = m[0]!;
      final tap = TapGestureRecognizer()..onTap = () => context.push(word.startsWith('@') ? '/person/${word.substring(1)}' : '/tag/${word.substring(1).toLowerCase()}');
      _taps.add(tap);
      spans.add(TextSpan(text: word, style: const TextStyle(color: Tone.accent), recognizer: tap));
      at = m.end;
    }
    spans.add(TextSpan(text: widget.text.substring(at)));
    return Text.rich(TextSpan(children: spans), style: widget.large ? Type.body.copyWith(fontSize: 18) : Type.body);
  }
}

class _Attachment extends StatelessWidget {
  const _Attachment(this.a);
  final Map<String, dynamic> a;
  @override
  Widget build(BuildContext context) {
    if (a['kind'] == 'civilization') {
      return Padding(padding: const EdgeInsets.only(top: Space.s), child: CivilizationTile(CivilizationCard.fromJson(a['civilization'] as Map<String, dynamic>), framed: true));
    }
    if (a['kind'] == 'post') return _Quote(a['post'] as Json?);
    return Container(
      margin: const EdgeInsets.only(top: Space.s),
      padding: const EdgeInsets.all(Space.m),
      width: double.infinity,
      decoration: _outline,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${disciplineNames[a['discipline']]} research', style: Type.caption),
        Text(a['name'] as String, style: Type.row),
        Text(a['summary'] as String, style: Type.small),
      ]),
    );
  }
}

final _outline = BoxDecoration(border: Border.all(color: Tone.line), borderRadius: BorderRadius.circular(12));

/// A quoted post, embedded one level deep.
class _Quote extends StatelessWidget {
  const _Quote(this.q);
  final Json? q;
  @override
  Widget build(BuildContext context) {
    final gone = q == null || q!['removed'] as bool;
    final author = gone || q!['author'] == null ? null : Person.fromJson(q!['author'] as Json);
    final civilization = gone || q!['civilization'] == null ? null : CivilizationCard.fromJson(q!['civilization'] as Json);
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: gone
          ? Container(width: double.infinity, padding: const EdgeInsets.all(Space.m), decoration: _outline, child: Text('This post is no longer available.', style: Type.small))
          : TapRow(
              onTap: () => context.push('/post/${q!['id']}'),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(Space.m),
                decoration: _outline,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (author != null) Avatar(seed: author.avatarSeed, name: author.displayName, size: 20) else if (civilization != null) Emblem(civilization.emblem, size: 20),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: author?.displayName ?? civilization?.name ?? 'Former resident', style: Type.smallStrong),
                          if (author != null) TextSpan(text: ' @${author.username}'),
                          TextSpan(text: ' \u00b7 ${ago(parseTime(q!['created_at']), DateTime.now().toUtc())}'),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Type.small.copyWith(color: Tone.textFaint),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text(q!['event_kind'] == null ? q!['body'] as String : '${eventText(q!['event_kind'] as String, q!['event_payload'] as Json)}.', maxLines: 6, overflow: TextOverflow.ellipsis, style: Type.small.copyWith(color: Tone.text)),
                ]),
              ),
            ),
    );
  }
}

/// The post being quoted, while writing.
class QuotePreview extends StatelessWidget {
  const QuotePreview(this.p, {super.key});
  final Post p;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          margin: const EdgeInsets.only(top: Space.xs),
          padding: const EdgeInsets.all(Space.m),
          decoration: _outline,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.author?.displayName ?? p.civilization?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.smallStrong),
            const SizedBox(height: 2),
            if (p.isSystem) _SystemBody(p) else Text(p.body, maxLines: 6, overflow: TextOverflow.ellipsis, style: Type.small.copyWith(color: Tone.text)),
          ]),
        ),
      );
}

class CivilizationTile extends StatelessWidget {
  const CivilizationTile(this.c, {super.key, this.framed = false});
  final CivilizationCard c;
  final bool framed;

  @override
  Widget build(BuildContext context) => TapRow(
        onTap: () => context.push('/civilization/${c.id}'),
        borderRadius: framed ? BorderRadius.circular(10) : null,
        child: Container(
          padding: framed ? const EdgeInsets.all(10) : const EdgeInsets.symmetric(horizontal: Space.page, vertical: 10),
          decoration: framed ? _outline : null,
          child: Row(children: [
            Emblem(c.emblem, size: 40),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, style: Type.row, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('${c.dormant ? 'Dormant' : c.era} on ${c.planetDesignation}', style: Type.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            const SizedBox(width: Space.s),
            PlanetArt(seed: c.planetSeed, classification: c.planetClass, water: c.planetWater, size: 36),
          ]),
        ),
      );
}

class _Actions extends ConsumerWidget {
  const _Actions(this.p, {this.large = false});
  final Post p;
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(signalActionsProvider);
    Widget item(IconData icon, String label, int? n, bool on, Color color, VoidCallback tap, {bool pop = false}) {
      final glyph = Icon(icon, size: large ? 22 : 18, color: on ? color : Tone.textFaint);
      return Semantics(
        button: true,
        selected: on,
        label: n == null || n == 0 ? label : '$label, $n',
        excludeSemantics: true,
        child: InkResponse(
          onTap: tap,
          radius: 22,
          child: SizedBox(
            width: large ? 48 : 60,
            height: large ? 46 : 36,
            child: Row(children: [
              if (pop) _Pop(on: on, child: glyph) else glyph,
              if (!large && n != null && n > 0) ...[const SizedBox(width: 5), Text(compact(n), style: Type.caption.copyWith(color: on ? color : Tone.textFaint))],
            ]),
          ),
        ),
      );
    }

    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      item(Icons.mode_comment_outlined, 'Reply', p.replyCount, false, Tone.text, () => context.push('/compose', extra: ComposeArgs(replyTo: p))),
      item(Icons.repeat_rounded, p.reposted ? 'Reposted' : 'Repost', p.repostCount, p.reposted, Tone.accent, () => _repost(context, ref)),
      item(p.reacted ? Icons.favorite_rounded : Icons.favorite_border_rounded, 'Like', p.reactionCount, p.reacted, Tone.like, pop: true, () {
        if (!p.reacted) HapticFeedback.lightImpact();
        attempt(context, () => actions.react(p));
      }),
      SizedBox(
        width: large ? 48 : 36,
        child: item(p.bookmarked ? Icons.bookmark_rounded : Icons.bookmark_outline_rounded, 'Save', null, p.bookmarked, Tone.accent, () => attempt(context, () => actions.bookmark(p))),
      ),
    ]);
  }

  void _repost(BuildContext context, WidgetRef ref) => showEpochSheet<void>(
        context,
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MenuRow(p.reposted ? 'Undo repost' : 'Repost', icon: Icons.repeat_rounded, () {
            Navigator.pop(c);
            HapticFeedback.lightImpact();
            attempt(context, () => ref.read(signalActionsProvider).repost(p));
          }),
          MenuRow('Quote', icon: Icons.edit_outlined, () {
            Navigator.pop(c);
            context.push('/compose', extra: ComposeArgs(quote: p));
          }),
        ]),
      );
}

/// A single quick swell when something is switched on.
class _Pop extends StatefulWidget {
  const _Pop({required this.on, required this.child});
  final bool on;
  final Widget child;
  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);
  late final _scale = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.7, end: 1.22).chain(CurveTween(curve: Curves.easeOut)), weight: 55),
    TweenSequenceItem(tween: Tween(begin: 1.22, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 45),
  ]).animate(_c);

  @override
  void didUpdateWidget(_Pop old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on && !MediaQuery.disableAnimationsOf(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _scale, child: widget.child);
}

void _menu(BuildContext context, WidgetRef ref, Post p) {
    final actions = ref.read(signalActionsProvider);
    showEpochSheet<void>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (p.body.isNotEmpty)
          MenuRow('Copy text', icon: Icons.copy_rounded, () {
            Clipboard.setData(ClipboardData(text: p.body));
            Navigator.pop(c);
            showMessage(context, 'Copied');
          }),
        if (p.mine)
          MenuRow('Delete post', icon: Icons.delete_outline_rounded, danger: true, () async {
            Navigator.pop(c);
            if (await confirm(context, title: 'Delete this post?', body: 'Replies stay, but your words are removed permanently.', action: 'Delete', danger: true) && context.mounted) {
              await attempt(context, () => actions.delete(p), success: 'Post deleted');
            }
          })
        else ...[
          if (p.author != null)
            MenuRow('Block @${p.author!.username}', icon: Icons.block_rounded, () async {
              Navigator.pop(c);
              if (await confirm(context, title: 'Block @${p.author!.username}?', body: 'You will not see each other\u2019s posts or replies. They are not told.', action: 'Block') && context.mounted) {
                await attempt(context, () => actions.block(p.author!.id, true), success: 'Blocked');
              }
            }),
          MenuRow('Report', icon: Icons.outlined_flag_rounded, danger: true, () {
            Navigator.pop(c);
            showReport(context, ref, p.isSystem ? 'civilization' : 'post', p.isSystem ? p.civilization!.id : p.id);
          }),
        ],
      ]),
    );
  }
class MenuRow extends StatelessWidget {
  const MenuRow(this.label, this.onTap, {super.key, this.icon, this.danger = false});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final color = danger ? Tone.loss : Tone.text;
    return TapRow(
      onTap: onTap,
      child: SizedBox(
        height: 48,
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 21, color: color), const SizedBox(width: 14)],
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.row.copyWith(color: color))),
        ]),
      ),
    );
  }
}

const _reasons = {
  'harassment': 'Harassment or bullying',
  'hate': 'Hate or discrimination',
  'sexual': 'Sexual content',
  'violence': 'Violence or threats',
  'spam': 'Spam or manipulation',
  'impersonation': 'Impersonation',
  'other': 'Something else',
};

void showReport(BuildContext context, WidgetRef ref, String kind, String id) {
  final actions = ref.read(signalActionsProvider);
  showEpochSheet<void>(
    context,
    (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Why are you reporting this?', style: Type.title),
      const SizedBox(height: Space.xs),
      Text('Reports are confidential and reviewed by a moderator.', style: Type.small),
      const SizedBox(height: Space.s),
      for (final r in _reasons.entries)
        MenuRow(r.value, () {
          Navigator.pop(c);
          attempt(context, () => actions.report(kind, id, r.key, ''), success: 'Thank you. A moderator will review it.');
        }),
    ]),
  );
}
