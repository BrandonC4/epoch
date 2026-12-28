import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../civilization/models.dart';
import '../civilization/wording.dart';
import '../signal/post_tile.dart';

typedef Subject = ({String kind, String id});

final historyProvider = FutureProvider.autoDispose.family<List<HistoryEvent>, Subject>((ref, s) async {
  final j = await ref.watch(apiProvider).call<List<dynamic>>('get_chronicle', {'p_subject_kind': s.kind, 'p_subject': s.id, 'p_limit': 100});
  return [for (final e in parseList(j)) HistoryEvent.fromJson(e)];
});

/// A dated record with a continuous line. Milestones carry a filled mark.
class Timeline extends StatelessWidget {
  const Timeline(this.events, {super.key});
  final List<HistoryEvent> events;

  static bool _major(String k) => const {'civilization.founded', 'era.entered', 'person.registered', 'person.founded_civilization', 'population.milestone'}.contains(k);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(children: [
          for (final (i, e) in events.indexed)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  width: 24,
                  child: CustomPaint(painter: _RailPainter(first: i == 0, last: i == events.length - 1, major: _major(e.kind))),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: Space.xl),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(eventText(e.kind, e.payload), style: _major(e.kind) ? Type.row : Type.small.copyWith(color: Tone.text, fontSize: 15)),
                      Text(dateTime(e.occurredAt), style: Type.caption),
                      if (e.civilization != null) Padding(padding: const EdgeInsets.only(top: Space.s), child: CivilizationTile(e.civilization!, framed: true)),
                    ]),
                  ),
                ),
              ]),
            ),
        ]),
      );
}

class _RailPainter extends CustomPainter {
  _RailPainter({required this.first, required this.last, required this.major});
  final bool first, last, major;
  @override
  void paint(Canvas canvas, Size size) {
    const c = Offset(5, 11);
    final line = Paint()..color = Tone.line..strokeWidth = 1.5;
    if (!first) canvas.drawLine(const Offset(5, 0), c, line);
    if (!last) canvas.drawLine(c, Offset(5, size.height), line);
    canvas.drawCircle(c, major ? 5 : 3.5, Paint()..color = Tone.ground);
    canvas.drawCircle(c, major ? 4.5 : 3, Paint()..color = major ? Tone.accent : Tone.textFaint);
  }

  @override
  bool shouldRepaint(_RailPainter o) => o.first != first || o.last != last || o.major != major;
}

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key, required this.subjectKind, required this.subjectId});
  final String subjectKind, subjectId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (kind: subjectKind, id: subjectId);
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: switch (ref.watch(historyProvider(key))) {
        AsyncValue(:final value?) => ListView(padding: const EdgeInsets.symmetric(vertical: Space.l), children: [ContentWidth(child: Timeline(value))]),
        AsyncValue(:final error?) => MessageView.error(error, onRetry: () => ref.invalidate(historyProvider(key))),
        _ => const LoadingView(),
      },
    );
  }
}
