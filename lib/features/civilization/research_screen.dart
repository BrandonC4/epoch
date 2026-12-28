import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/live.dart';
import '../../core/widgets/widgets.dart';
import 'facility_sheet.dart';
import 'home_controller.dart';
import 'home_screen.dart' show ProgressRow;
import 'models.dart';
import 'wording.dart';

class ResearchScreen extends ConsumerStatefulWidget {
  const ResearchScreen({super.key});
  @override
  ConsumerState<ResearchScreen> createState() => _ResearchScreenState();
}

class _ResearchScreenState extends ConsumerState<ResearchScreen> {
  bool _map = false;

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(homeProvider);
    final s = home.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Research')),
      body: s == null
          ? home.hasError ? MessageView.error(home.error!, onRetry: () => ref.invalidate(homeProvider)) : const LoadingView()
          : Column(children: [
              ContentWidth(child: _Header(s)),
              Segments(options: const {false: 'Projects', true: 'Dependency map'}, value: _map, onChanged: (v) => setState(() => _map = v)),
              Expanded(child: _map ? _TechMap(s) : ContentWidth(child: _TechList(s))),
            ]),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.s);
  final Snapshot s;
  @override
  Widget build(BuildContext context) {
    final k = s.stocks['research']!;
    final active = s.activeResearch;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.s),
        child: Live(
          builder: (_) => Text.rich(TextSpan(children: [
            TextSpan(text: amount(s.live(k)), style: Type.display),
            TextSpan(text: '  of ${amount(k.cap!)}  ', style: Type.row.copyWith(color: Tone.textSoft)),
            TextSpan(text: '${rate(k.rate)}/h', style: Type.row.copyWith(color: Tone.accent)),
          ])),
        ),
      ),
      if (active != null) ProgressRow(title: active.name, startedAt: active.startedAt!, completesAt: active.completesAt!, now: () => s.now, onTap: () => _open(context, active.key)),
    ]);
  }
}

void _open(BuildContext context, String key) => showEpochSheet<void>(context, (_) => _TechSheet(key));

Color _toneOf(TechState s) => switch (s) {
      TechState.complete => Tone.accent,
      TechState.active => Tone.attention,
      TechState.available => Tone.text,
      _ => Tone.textFaint,
    };

class _TechList extends StatelessWidget {
  const _TechList(this.s);
  final Snapshot s;

  @override
  Widget build(BuildContext context) {
    final groups = <(String, List<Technology>)>[
      ('Available now', [for (final t in s.technologies) if (t.state == TechState.available) t]),
      ('Needs other research', [for (final t in s.technologies) if (t.state == TechState.locked) t]),
      ('Later eras', [for (final t in s.technologies) if (t.state == TechState.later) t]),
      ('Complete', [for (final t in s.technologies) if (t.state == TechState.complete) t]),
    ];
    return ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
      if (s.facility('laboratory').level == 0)
        TapRow(
          onTap: () => showFacility(context, 'laboratory'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, 0),
            child: Text('Build a research laboratory to begin any project.', style: Type.row.copyWith(color: Tone.attention)),
          ),
        ),
      for (final (name, items) in groups)
        if (items.isNotEmpty) ...[
          SectionHeader(name),
          for (final t in items) _TechRow(s, t),
        ],
    ]);
  }
}

class _TechRow extends StatelessWidget {
  const _TechRow(this.s, this.t);
  final Snapshot s;
  final Technology t;
  @override
  Widget build(BuildContext context) {
    final blocked = [for (final r in t.requires) if (s.technology(r)?.state != TechState.complete) technologyName(r)];
    return TapRow(
      onTap: () => _open(context, t.key),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.name, style: Type.row.copyWith(color: t.state.index >= TechState.locked.index ? Tone.textSoft : Tone.text)),
              Text(
                [disciplineNames[t.discipline]!, if (t.state == TechState.locked) 'after ${blocked.join(' and ')}' else _benefit(t)].join(', '),
                style: Type.small,
              ),
            ]),
          ),
          const SizedBox(width: Space.m),
          if (t.state == TechState.complete)
            const Icon(Icons.check_rounded, color: Tone.accent, size: 20)
          else
            Text(amount(t.cost['research'] ?? 0), style: Type.row.copyWith(color: t.state == TechState.available ? Tone.text : Tone.textFaint)),
        ]),
      ),
    );
  }
}

String _benefit(Technology t) => [for (final u in t.unlocks) 'unlocks ${u.toLowerCase()}', for (final e in t.effects) effectText(e).toLowerCase()].join(', ').replaceFirst(RegExp(r'^$'), 'opens further research');

class _TechSheet extends ConsumerWidget {
  const _TechSheet(this.techKey);
  final String techKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(homeProvider).value;
    final t = s?.technology(techKey);
    if (s == null || t == null) return const SizedBox(height: 120, child: LoadingView());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(disciplineNames[t.discipline]!, style: Type.small),
      Text(t.name, style: Type.title),
      const SizedBox(height: Space.xs),
      Text(t.summary, style: Type.body.copyWith(color: Tone.textSoft)),
      const SizedBox(height: Space.m),
      for (final u in t.unlocks) KeyValueRow('Unlocks', u, valueColor: Tone.accent),
      for (final e in t.effects) KeyValueRow('Effect', effectText(e), valueColor: Tone.accent),
      if (t.requires.isNotEmpty) KeyValueRow('Requires', t.requires.map(technologyName).join('\n')),
      const Padding(padding: EdgeInsets.symmetric(vertical: Space.s), child: Divider()),
      switch (t.state) {
        TechState.complete => Text('Complete.', style: Type.row.copyWith(color: Tone.accent)),
        TechState.active => ProgressRow(title: 'In progress', startedAt: t.startedAt!, completesAt: t.completesAt!, now: () => s.now),
        TechState.later => Text('Available in the ${eraNames[t.era]}.', style: Type.row.copyWith(color: Tone.attention)),
        _ => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CostTable(s: s, cost: t.cost),
            KeyValueRow('Time', duration(t.time)),
            const SizedBox(height: Space.m),
            Live(builder: (_) {
              final active = s.activeResearch;
              final wait = s.timeToAfford(t.cost);
              final cap = s.stocks['research']!.cap!;
              final reason = t.state == TechState.locked
                  ? 'Complete the required research first'
                  : s.facility('laboratory').level == 0
                      ? 'Build a research laboratory first'
                      : active != null
                          ? '${active.name} is in progress'
                          : s.canAfford(t.cost)
                              ? null
                              : wait != null
                                  ? 'Affordable in ${duration(wait)}'
                                  : (t.cost['research'] ?? 0) > cap
                                      ? 'Expand laboratories to hold this much research'
                                      : 'Not affordable yet';
              return EpochButton('Begin research', detail: reason, onPressed: reason != null
                  ? null
                  : () async {
                      final done = await attempt(context, () => ref.read(homeProvider.notifier).research(t.key));
                      if (done && context.mounted) {
                        await offerAlerts(context, ref, t.time);
                        if (context.mounted) Navigator.of(context).pop();
                      }
                    });
            }),
          ]),
      },
    ]);
  }
}

/// Dependencies read left to right; each discipline keeps to its own band.
class _TechMap extends StatelessWidget {
  const _TechMap(this.s);
  final Snapshot s;

  static const _w = 148.0, _h = 58.0, _gx = 44.0, _gy = 14.0, _pad = 20.0;

  @override
  Widget build(BuildContext context) {
    final byKey = {for (final t in s.technologies) t.key: t};
    final depth = <String, int>{};
    int depthOf(String k) => depth[k] ??= byKey[k]!.requires.where(byKey.containsKey).fold(0, (d, r) => math.max(d, depthOf(r) + 1));
    final place = <String, Offset>{};
    final bands = <(String, double)>[];
    var top = _pad;
    var columns = 0;
    for (final d in disciplineNames.keys) {
      final items = [for (final t in s.technologies) if (t.discipline == d) t];
      if (items.isEmpty) continue;
      bands.add((disciplineNames[d]!, top));
      final used = <int, int>{};
      for (final t in items) {
        final c = depthOf(t.key);
        final row = used.update(c, (v) => v + 1, ifAbsent: () => 0);
        columns = math.max(columns, c + 1);
        place[t.key] = Offset(_pad + c * (_w + _gx), top + 24 + row * (_h + _gy));
      }
      top += 24 + (used.values.fold(0, math.max) + 1) * (_h + _gy) + 18;
    }
    final size = Size(_pad * 2 + columns * (_w + _gx) - _gx, top + _pad);
    return InteractiveViewer(
      constrained: false,
      minScale: 0.45,
      maxScale: 1.6,
      boundaryMargin: const EdgeInsets.all(80),
      child: SizedBox.fromSize(
        size: size,
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _EdgePainter(s.technologies, place, const Size(_w, _h)))),
          for (final (name, y) in bands) Positioned(left: _pad, top: y, child: Text(name, style: Type.caption)),
          for (final t in s.technologies)
            Positioned.fromRect(
              rect: place[t.key]! & const Size(_w, _h),
              child: Semantics(
                button: true,
                label: '${t.name}, ${t.state.name}',
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => _open(context, t.key),
                  child: Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: t.state == TechState.complete ? const Color(0xFF22302B) : Tone.raised,
                      borderRadius: BorderRadius.circular(8),
                      border: t.state == TechState.active || t.state == TechState.available ? Border.all(color: _toneOf(t.state).withValues(alpha: 0.7)) : null,
                    ),
                    child: Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: Type.smallStrong.copyWith(fontSize: 13, height: 1.25, color: _toneOf(t.state))),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.techs, this.place, this.node);
  final List<Technology> techs;
  final Map<String, Offset> place;
  final Size node;

  @override
  void paint(Canvas canvas, Size size) {
    final done = {for (final t in techs) if (t.state == TechState.complete) t.key};
    for (final t in techs) {
      for (final r in t.requires) {
        final from = place[r];
        if (from == null) continue;
        final a = from + Offset(node.width, node.height / 2);
        final b = place[t.key]! + Offset(0, node.height / 2);
        final mid = b.dx - 22;
        canvas.drawPath(
          Path()..moveTo(a.dx, a.dy)..lineTo(mid, a.dy)..lineTo(mid, b.dy)..lineTo(b.dx, b.dy),
          Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = done.contains(r) ? Tone.accent.withValues(alpha: 0.7) : const Color(0xFF3B454A),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_EdgePainter o) => o.techs != techs;
}
