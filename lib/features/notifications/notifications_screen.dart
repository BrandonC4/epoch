import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import '../civilization/home_controller.dart';
import '../civilization/models.dart';
import '../civilization/wording.dart';

typedef Notice = ({int id, String kind, Json payload, DateTime at, bool read, Person? actor});

final noticesProvider = FutureProvider.autoDispose<List<Notice>>((ref) async {
  final api = ref.watch(apiProvider);
  final j = await api.call<List<dynamic>>('get_notifications', {'p_limit': 100});
  final items = [
    for (final n in parseList(j))
      (id: n['id'] as int, kind: n['kind'] as String, payload: n['payload'] as Json, at: parseTime(n['created_at']), read: n['read'] as bool, actor: n['actor'] == null ? null : Person.fromJson(n['actor'] as Json)),
  ];
  if (items.any((n) => !n.read)) {
    await api.call<void>('mark_notifications_read', {'p_up_to': items.first.id});
    await ref.read(homeProvider.notifier).refresh();
  }
  return items;
});

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  /// Likes and reposts of one post, and runs of new followers, read as one line.
  static List<List<Notice>> _grouped(List<Notice> all) {
    final groups = <List<Notice>>[];
    final open = <String, List<Notice>>{};
    for (final n in all) {
      final key = switch (n.kind) {
        'social.reaction' || 'social.repost' => '${n.kind}/${n.payload['post_id']}/${n.read}',
        'social.follow' => '${n.kind}/${n.read}/${n.at.toLocal().year}-${n.at.toLocal().month}-${n.at.toLocal().day}',
        _ => '${n.id}',
      };
      final g = open[key];
      if (g == null) {
        groups.add(open[key] = [n]);
      } else if (!g.any((x) => x.actor?.id == n.actor?.id)) {
        g.add(n);
      }
    }
    return groups;
  }

  static (IconData, Color) _icon(String kind) => switch (kind) {
        'social.reaction' => (Icons.favorite_rounded, Tone.like),
        'social.repost' => (Icons.repeat_rounded, Tone.accent),
        'social.follow' => (Icons.person_rounded, Tone.textSoft),
        _ when kind.startsWith('social') => (Icons.mode_comment_rounded, Tone.textSoft),
        _ when kind.startsWith('research') => (Icons.science_outlined, Tone.textSoft),
        _ => (Icons.domain_outlined, Tone.textSoft),
      };

  static String _text(List<Notice> g) {
    final n = g.first;
    final first = n.actor?.displayName ?? 'Someone';
    final who = g.length == 1 ? first : g.length == 2 ? '$first and ${g[1].actor?.displayName ?? 'someone'}' : '$first and ${g.length - 1} others';
    return switch (n.kind) {
      'social.reply' => '$who replied to you',
      'social.mention' => '$who mentioned you',
      'social.reaction' => '$who liked your post',
      'social.repost' => '$who reposted your post',
      'social.quote' => '$who quoted your post',
      'social.follow' => '$who followed you',
      _ => eventText(n.kind, n.payload),
    };
  }

  static String _target(Notice n) => switch (n.kind) {
        'social.follow' => '/person/${n.actor?.username}',
        _ when n.payload['post_id'] != null => '/post/${n.payload['post_id']}',
        'research.completed' => '/home/research',
        _ => '/home/infrastructure',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(noticesProvider);
    final now = DateTime.now().toUtc();
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications'), actions: [
        IconButton(tooltip: 'Notification settings', icon: const Icon(Icons.tune_rounded), onPressed: () => context.push('/settings')),
        const SizedBox(width: Space.xs),
      ]),
      body: switch (async) {
        AsyncValue(:final value?) => value.isEmpty
            ? const MessageView(title: 'Nothing yet', body: 'Completed work, replies and new followers will appear here.')
            : _list(context, _grouped(value), now),
        AsyncValue(:final error?) => MessageView.error(error, onRetry: () => ref.invalidate(noticesProvider)),
        _ => const LoadingView(),
      },
    );
  }

  Widget _list(BuildContext context, List<List<Notice>> groups, DateTime now) => ListView.separated(
        itemCount: groups.length,
        separatorBuilder: (_, _) => const Divider(),
        itemBuilder: (_, i) {
          final g = groups[i], n = g.first;
          final (icon, color) = _icon(n.kind);
          final excerpt = n.payload['excerpt'] as String? ?? '';
          final faces = [for (final x in g.take(6)) if (x.actor != null) Avatar(seed: x.actor!.avatarSeed, name: x.actor!.displayName, size: 30)];
          return ContentWidth(
            child: TapRow(
              onTap: () => n.actor == null && n.payload['post_id'] == null ? context.go(_target(n)) : context.push(_target(n)),
              child: ColoredBox(
                color: n.read ? Colors.transparent : const Color(0xFF161B1E),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 34, child: Align(alignment: Alignment.topLeft, child: Icon(icon, size: 22, color: color))),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (faces.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [for (final f in faces) Padding(padding: const EdgeInsets.only(right: 4), child: f)])),
                        Text(_text(g), style: Type.row),
                        if (excerpt.isNotEmpty) Text(excerpt, maxLines: 2, overflow: TextOverflow.ellipsis, style: Type.small),
                      ]),
                    ),
                    const SizedBox(width: Space.m),
                    Text(ago(n.at, now), style: Type.caption),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}
