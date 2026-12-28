import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import '../civilization/models.dart';
import '../signal/post_tile.dart' show CivilizationTile;
import '../signal/search_screen.dart' show SearchField;

class ChartedSystem {
  ChartedSystem.fromJson(Json j)
      : id = j['id'] as int,
        name = j['name'] as String,
        sector = j['sector'] as String,
        starClass = j['star_class'] as String,
        designation = j['designation'] as String,
        classification = j['classification'] as String,
        seed = j['seed'] as int,
        water = parseNum(j['water']),
        at = Offset(parseNum(j['x']), parseNum(j['y'])),
        mine = j['mine'] as bool? ?? false,
        civilization = j['civilization'] == null ? null : CivilizationCard.fromJson(j['civilization'] as Json);
  final int id, seed;
  final String name, sector, starClass, designation, classification;
  final double water;
  final Offset at;
  final bool mine;
  final CivilizationCard? civilization;
}

typedef UniverseView = ({int charted, int civilizations, List<ChartedSystem> systems});

final universeProvider = FutureProvider.autoDispose.family<UniverseView, String>((ref, q) async {
  final j = await ref.watch(apiProvider).call<Json>('get_universe', {'p_query': q, 'p_limit': 500});
  return (charted: j['charted'] as int, civilizations: j['civilizations'] as int, systems: [for (final s in parseList(j['systems'])) ChartedSystem.fromJson(s)]);
});

class UniverseScreen extends ConsumerStatefulWidget {
  const UniverseScreen({super.key});
  @override
  ConsumerState<UniverseScreen> createState() => _UniverseScreenState();
}

class _UniverseScreenState extends ConsumerState<UniverseScreen> {
  bool _list = false;
  String _q = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(universeProvider(_q));
    final v = async.value;
    return Scaffold(
      appBar: AppBar(titleSpacing: Space.page, title: Text('Universe', style: Type.title)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s),
          child: SearchField(hint: 'Civilization, planet or sector', onChanged: (t) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), () => mounted ? setState(() => _q = t.trim()) : null);
          }),
        ),
        Segments(options: const {false: 'Chart', true: 'Directory'}, value: _list, onChanged: (x) => setState(() => _list = x)),
        Expanded(
          child: v == null
              ? async.hasError ? MessageView.error(async.error!, onRetry: () => ref.invalidate(universeProvider(_q))) : const LoadingView()
              : v.systems.isEmpty
                  ? MessageView(title: 'No results', body: 'Nothing on record matches \u201c$_q\u201d.')
                  : _list
                      ? _Directory(v)
                      : _Chart(v, key: ValueKey(_q)),
        ),
      ]),
    );
  }
}

class _Directory extends StatelessWidget {
  const _Directory(this.v);
  final UniverseView v;
  @override
  Widget build(BuildContext context) {
    final items = [for (final s in v.systems) if (s.civilization != null) s.civilization!];
    return ListView.builder(
      itemCount: items.length + 1,
      itemBuilder: (_, i) => ContentWidth(
        child: i == 0
            ? Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, Space.s),
                child: Text('${count(v.civilizations, 'civilization')} in ${count(v.charted, 'charted system')}', style: Type.small),
              )
            : CivilizationTile(items[i - 1]),
      ),
    );
  }
}

class _Chart extends StatefulWidget {
  const _Chart(this.v, {super.key});
  final UniverseView v;
  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> {
  Offset _centre = Offset.zero; // chart coordinates at the middle of the view
  double _scale = 5; // points per chart unit
  double _startScale = 5;
  Offset _startCentre = Offset.zero;
  Offset _startFocal = Offset.zero;
  int? _selected;

  @override
  void initState() {
    super.initState();
    final systems = widget.v.systems;
    _centre = (systems.where((s) => s.mine).firstOrNull ?? systems.first).at;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        final mid = size.center(Offset.zero);
        Offset toView(Offset p) => mid + (p - _centre) * _scale;
        final chosen = widget.v.systems.where((s) => s.id == _selected).firstOrNull;
        return Stack(children: [
          Semantics(
            label: 'Star chart with ${count(widget.v.systems.length, 'system')}. Use the directory for a list.',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (d) {
                _startScale = _scale;
                _startCentre = _centre;
                _startFocal = d.localFocalPoint;
              },
              onScaleUpdate: (d) => setState(() {
                _scale = (_startScale * d.scale).clamp(0.8, 24);
                final anchor = _startCentre + (_startFocal - mid) / _startScale;
                _centre = anchor - (d.localFocalPoint - mid) / _scale;
              }),
              onTapUp: (d) {
                ChartedSystem? best;
                var dist = 28.0;
                for (final s in widget.v.systems) {
                  final x = (toView(s.at) - d.localPosition).distance;
                  if (x < dist) (best, dist) = (s, x);
                }
                setState(() => _selected = best?.id);
              },
              child: CustomPaint(size: size, painter: _ChartPainter(widget.v.systems, _centre, _scale, _selected)),
            ),
          ),
          Positioned(
            left: Space.page,
            top: Space.l,
            child: IgnorePointer(child: Text('${count(widget.v.charted, 'system')} charted', style: Type.caption)),
          ),
          if (chosen != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: Tone.raised,
                padding: const EdgeInsets.all(Space.page),
                child: TapRow(
                  onTap: chosen.civilization == null ? null : () => context.push('/civilization/${chosen.civilization!.id}'),
                  child: Row(children: [
                    PlanetArt(seed: chosen.seed, classification: chosen.classification, water: chosen.water, size: 56),
                    const SizedBox(width: Space.l),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(chosen.civilization?.name ?? chosen.designation, style: Type.heading),
                        Text('${chosen.designation}, ${chosen.classification} world', style: Type.small),
                        Text('${chosen.name} system, ${chosen.starClass}, sector ${chosen.sector}', style: Type.caption),
                      ]),
                    ),
                    if (chosen.civilization != null) const Icon(Icons.chevron_right_rounded, color: Tone.textFaint),
                  ]),
                ),
              ),
            ),
        ]);
      });
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.systems, this.centre, this.scale, this.selected);
  final List<ChartedSystem> systems;
  final Offset centre;
  final double scale;
  final int? selected;

  static Color _star(String k) => switch (k[0]) {
        'F' => const Color(0xFFDDE3E6),
        'G' => const Color(0xFFE8DDBB),
        'K' => const Color(0xFFD9B48A),
        _ => const Color(0xFFC98F78),
      };

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final mid = size.center(Offset.zero);
    Offset view(Offset p) => mid + (p - centre) * scale;
    final topLeft = centre - mid / scale, bottomRight = centre + mid / scale;

    // Sector graticule: every 50 units, matching the sector codes.
    final grid = Paint()..color = Tone.line.withValues(alpha: 0.8)..strokeWidth = 1;
    if (scale > 1.2) {
      for (var x = (topLeft.dx / 50).floor() * 50.0; x <= bottomRight.dx; x += 50) {
        final v = view(Offset(x, 0)).dx;
        canvas.drawLine(Offset(v, 0), Offset(v, size.height), grid);
        _label(canvas, 'S${((x / 50).floor() + 500).toString().padLeft(3, '0')}', Offset(v + 6, size.height - 20), Tone.textFaint);
      }
      for (var y = (topLeft.dy / 50).floor() * 50.0; y <= bottomRight.dy; y += 50) {
        final v = view(Offset(0, y)).dy;
        canvas.drawLine(Offset(0, v), Offset(size.width, v), grid);
      }
    }
    // Distance rings from the origin of the survey.
    final ring = Paint()..style = PaintingStyle.stroke..color = Tone.line;
    for (final r in const [25.0, 100.0, 200.0, 400.0]) {
      canvas.drawCircle(view(Offset.zero), r * scale, ring);
    }

    for (final s in systems) {
      final p = view(s.at);
      if (p.dx < -40 || p.dy < -40 || p.dx > size.width + 40 || p.dy > size.height + 40) continue;
      final r = math.max(1.8, math.min(5.0, 2.2 + scale * 0.14));
      canvas.drawCircle(p, r, Paint()..color = _star(s.starClass));
      if (s.civilization != null) {
        canvas.drawCircle(p, r + 5, Paint()..style = PaintingStyle.stroke..strokeWidth = s.mine ? 1.8 : 1..color = s.mine ? Tone.accent : Tone.textFaint);
      }
      if (s.id == selected) {
        final l = Paint()..color = Tone.text..strokeWidth = 1.4;
        for (var i = 0; i < 4; i++) {
          final d = Offset.fromDirection(i * math.pi / 2);
          canvas.drawLine(p + d * (r + 9), p + d * (r + 16), l);
        }
      }
      if (scale > 3 || s.mine) _label(canvas, s.civilization?.name ?? s.name, p + Offset(r + 10, -8), s.mine ? Tone.text : Tone.textSoft);
    }

    // Scale bar.
    final unit = scale > 10 ? 5.0 : scale > 3 ? 10.0 : 50.0;
    final y = size.height - 40, x = size.width - 20 - unit * scale;
    final bar = Paint()..color = Tone.textSoft..strokeWidth = 1.2;
    canvas.drawLine(Offset(x, y), Offset(size.width - 20, y), bar);
    canvas.drawLine(Offset(x, y - 4), Offset(x, y + 4), bar);
    canvas.drawLine(Offset(size.width - 20, y - 4), Offset(size.width - 20, y + 4), bar);
    _label(canvas, '${unit.round()} ly', Offset(x, y - 22), Tone.textSoft);
  }

  void _label(Canvas canvas, String text, Offset at, Color color) {
    final p = TextPainter(text: TextSpan(text: text, style: Type.caption.copyWith(fontSize: 11.5, color: color)), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '\u2026')..layout(maxWidth: 160);
    p.paint(canvas, at);
    p.dispose();
  }

  @override
  bool shouldRepaint(_ChartPainter o) => o.centre != centre || o.scale != scale || o.selected != selected || o.systems != systems;
}
