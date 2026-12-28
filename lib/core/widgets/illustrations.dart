import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// Small deterministic generator (mulberry32), so a seed draws the same planet on every device.
class SeededRandom {
  SeededRandom(int seed) : _state = (seed ^ (seed >> 32)) & 0xFFFFFFFF;
  int _state;

  double next() {
    _state = (_state + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _state;
    t = _imul(t ^ (t >> 15), t | 1);
    t ^= (t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF;
    t &= 0xFFFFFFFF;
    return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296;
  }

  static int _imul(int a, int b) => (a * b) & 0xFFFFFFFF;
  double range(double lo, double hi) => lo + (hi - lo) * next();
  int below(int n) => (next() * n).floor();
}

class PlanetPalette {
  const PlanetPalette(this.base, this.land, this.relief, this.cap);
  final Color base, land, relief, cap;

  static PlanetPalette of(String classification) => switch (classification) {
        'temperate' => const PlanetPalette(Color(0xFF5F8791), Color(0xFF9DB08E), Color(0xFF7D9474), Color(0xFFDDE2DC)),
        'oceanic' => const PlanetPalette(Color(0xFF4C7688), Color(0xFF9DB7A6), Color(0xFF6C9297), Color(0xFFD5E0E0)),
        'arid' => const PlanetPalette(Color(0xFFBE9A6C), Color(0xFFD5B88B), Color(0xFF9C7A53), Color(0xFFE6DBC4)),
        'glacial' => const PlanetPalette(Color(0xFFAABDC2), Color(0xFFD9E1E0), Color(0xFF86A0A9), Color(0xFFF0F2EE)),
        'volcanic' => const PlanetPalette(Color(0xFF6B5650), Color(0xFF8F6A5C), Color(0xFFC08A69), Color(0xFFA9958B)),
        _ => const PlanetPalette(Color(0xFF587F75), Color(0xFF86A67F), Color(0xFF64875F), Color(0xFFD3DCCB)),
      };
}

/// A planet drawn from its seed and lit from the upper left. No textures, no assets.
class PlanetArt extends StatelessWidget {
  const PlanetArt({super.key, required this.seed, required this.classification, required this.water, this.size = 120, this.orbit = false, this.label});
  final int seed;
  final String classification;
  final double water;
  final double size;
  final bool orbit;
  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: label ?? 'Illustration of a $classification planet',
        child: RepaintBoundary(
          child: CustomPaint(size: Size.square(size), painter: _PlanetPainter(seed, classification, water, orbit)),
        ),
      );
}

class _PlanetPainter extends CustomPainter {
  _PlanetPainter(this.seed, this.classification, this.water, this.orbit);
  final int seed;
  final String classification;
  final double water;
  final bool orbit;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = SeededRandom(seed);
    final p = PlanetPalette.of(classification);
    final c = size.center(Offset.zero);
    final r = size.width * (orbit ? 0.36 : 0.5);
    final tilt = rnd.range(-0.5, 0.5);

    if (orbit) {
      final line = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Tone.textFaint.withValues(alpha: 0.5);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(tilt * 0.6 - 0.25);
      final rect = Rect.fromCenter(center: Offset.zero, width: size.width * 0.99, height: size.width * 0.27);
      canvas.drawOval(rect, line);
      final a = rnd.range(0.2, 1.2);
      canvas.drawCircle(Offset(math.cos(a) * rect.width / 2, math.sin(a) * rect.height / 2), math.max(2, size.width * 0.012), Paint()..color = Tone.text);
      canvas.restore();
    }

    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r, Paint()..color = p.base);
    canvas.translate(c.dx, c.dy);
    canvas.rotate(tilt);

    // Landmasses, tinted by elevation the way a survey map is: shelf, lowland, upland, summit.
    final detail = size.width < 70 ? 2 : size.width < 160 ? 3 : 4;
    final n = 4 + ((100 - water) / 14).round();
    final scale = 0.20 + (100 - water) / 100 * 0.30;
    final lands = <(Offset, List<Offset>)>[];
    for (var i = 0; i < n; i++) {
      final at = Offset.fromDirection(rnd.range(0, math.pi * 2), math.sqrt(rnd.next()) * r * 0.95);
      final radius = r * scale * rnd.range(0.35, 1.25);
      lands.add((at, _coast(rnd, radius, detail)));
    }
    final summit = Color.lerp(p.relief, p.cap, 0.35)!;
    final shelf = Color.lerp(p.base, p.land, 0.28)!;
    for (final (k, color) in [(1.16, shelf), (1.0, p.land), (0.66, p.relief), (0.3, summit)]) {
      final paint = Paint()..color = color;
      for (final (at, coast) in lands) {
        canvas.drawPath(Path()..addPolygon([for (final o in coast) at + o * k], true), paint);
      }
    }
    // Polar caps share the same fractured edge.
    final cap = classification == 'glacial' ? 0.42 : classification == 'arid' || classification == 'volcanic' ? 0.10 : 0.20;
    for (final sign in const [-1.0, 1.0]) {
      final reach = r * cap * rnd.range(0.7, 1.3);
      final edge = _coast(rnd, reach, detail);
      canvas.drawPath(Path()..addPolygon([for (final o in edge) Offset(o.dx * 2.1, sign * r * 1.02 + o.dy * 0.8)], true), Paint()..color = p.cap);
    }
    // Graticule.
    if (size.width >= 90) {
      final grid = Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(0.5, size.width * 0.0022)..color = Tone.ground.withValues(alpha: 0.16);
      for (var i = 1; i <= 2; i++) {
        canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: r * 2 * math.sin(i * math.pi / 6), height: r * 2), grid);
      }
      canvas.drawLine(Offset(0, -r), Offset(0, r), grid);
      for (var i = -2; i <= 2; i++) {
        final y = r * math.sin(i * math.pi / 6);
        canvas.drawLine(Offset(-r, y), Offset(r, y), grid);
      }
    }
    canvas.restore();

    final disc = Rect.fromCircle(center: c, radius: r + 0.5);
    // Sphere: daylight falls away from the upper left into night.
    canvas.drawOval(
      disc,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.5, -0.55),
          radius: 0.98,
          colors: [for (final a in const [0.0, 0.04, 0.42, 0.86, 0.95]) const Color(0xFF05070A).withValues(alpha: a)],
          stops: const [0, 0.42, 0.7, 0.93, 1],
        ).createShader(disc),
    );
  }

  /// An irregular outline around the origin, refined by midpoint displacement.
  List<Offset> _coast(SeededRandom rnd, double radius, int detail) {
    var pts = [
      for (var i = 0; i < 8; i++) Offset.fromDirection((i + rnd.range(-0.3, 0.3)) / 8 * math.pi * 2, radius * rnd.range(0.5, 1.25)).scale(1.3, 0.85),
    ];
    var rough = 0.24;
    for (var d = 0; d < detail; d++) {
      final next = <Offset>[];
      for (var i = 0; i < pts.length; i++) {
        final a = pts[i], b = pts[(i + 1) % pts.length];
        final edge = b - a;
        next
          ..add(a)
          ..add(a + edge * 0.5 + Offset(-edge.dy, edge.dx) * rnd.range(-rough, rough));
      }
      pts = next;
      rough *= 0.92;
    }
    return pts;
  }

  @override
  bool shouldRepaint(_PlanetPainter o) => o.seed != seed || o.classification != classification || o.water != water || o.orbit != orbit;
}

class EmblemSpec {
  const EmblemSpec(this.field, this.mark, this.tone);
  factory EmblemSpec.fromJson(Map<String, dynamic> j) => EmblemSpec(j['field'] as int, j['mark'] as int, j['tone'] as int);
  final int field, mark, tone;

  static const fields = 6, marks = 12, tones = 6;
  static const _pairs = [
    (Color(0xFFE2E0D6), Color(0xFF1C2225)),
    (Color(0xFF92B4A5), Color(0xFF17211E)),
    (Color(0xFFC6A574), Color(0xFF231C12)),
    (Color(0xFF7E9DB0), Color(0xFF141E25)),
    (Color(0xFFC08D7E), Color(0xFF241713)),
    (Color(0xFF3A464B), Color(0xFFE2E0D6)),
  ];
  (Color, Color) get colors => _pairs[tone % tones];

  EmblemSpec copyWith({int? field, int? mark, int? tone}) => EmblemSpec(field ?? this.field, mark ?? this.mark, tone ?? this.tone);
}

class Emblem extends StatelessWidget {
  const Emblem(this.spec, {super.key, this.size = 40});
  final EmblemSpec spec;
  final double size;
  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _EmblemPainter(spec.field, spec.mark, spec.tone)));
}

class _EmblemPainter extends CustomPainter {
  _EmblemPainter(this.field, this.mark, this.tone);
  final int field, mark, tone;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final c = size.center(Offset.zero);
    final (bg, fg) = EmblemSpec(field, mark, tone).colors;
    canvas.drawPath(_field(s, c), Paint()..color = bg);
    final fill = Paint()..color = fg;
    final line = Paint()..color = fg..style = PaintingStyle.stroke..strokeWidth = s * 0.055..strokeCap = StrokeCap.butt;
    final u = s * 0.25;
    switch (mark) {
      case 0: // Rising star over a horizon
        canvas.drawCircle(c.translate(0, -u * 0.15), u * 0.42, fill);
        canvas.drawLine(c + Offset(-u, u * 0.6), c + Offset(u, u * 0.6), line);
      case 1: // Orbit
        canvas.drawCircle(c, u * 0.4, fill);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(-0.5);
        canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: u * 2.3, height: u * 0.95), line);
        canvas.restore();
      case 2: // Three strata
        for (var i = -1; i <= 1; i++) {
          canvas.drawLine(c + Offset(-u * (1 - i * 0.2), i * u * 0.6), c + Offset(u * (1 - i * 0.2), i * u * 0.6), line);
        }
      case 3: // Four-pointed star
        canvas.drawPath(_star(c, 4, u * 1.15, u * 0.32), fill);
      case 4: // Arches
        for (final k in const [1.0, 0.5]) {
          canvas.drawArc(Rect.fromCircle(center: c.translate(0, u * 0.55), radius: u * k), math.pi, math.pi, false, line);
        }
      case 5: // Ascending columns
        for (var i = 0; i < 3; i++) {
          final h = u * (0.7 + i * 0.6);
          canvas.drawRect(Rect.fromLTWH(c.dx - u * 0.9 + i * u * 0.68, c.dy + u * 0.95 - h, u * 0.44, h), fill);
        }
      case 6: // Eclipse
        canvas.drawCircle(c, u * 0.95, fill);
        canvas.drawCircle(c.translate(u * 0.35, -u * 0.2), u * 0.72, Paint()..color = bg);
      case 7: // Lattice
        for (var a = 0; a < 3; a++) {
          final d = Offset.fromDirection(a * math.pi / 3 + math.pi / 6, u);
          canvas.drawLine(c - d, c + d, line);
        }
      case 8: // Confluence
        canvas.drawPath(Path()..moveTo(c.dx - u, c.dy - u * 0.8)..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + u)
          ..moveTo(c.dx + u, c.dy - u * 0.8)..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + u), line);
      case 9: // Nested squares
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(math.pi / 4);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: u * 1.5, height: u * 1.5), line);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: u * 0.6, height: u * 0.6), fill);
        canvas.restore();
      case 10: // Eight rays
        for (var a = 0; a < 8; a++) {
          canvas.drawLine(c + Offset.fromDirection(a * math.pi / 4, u * 0.45), c + Offset.fromDirection(a * math.pi / 4, u), line);
        }
      default: // Constellation
        final pts = [Offset(-u * 0.9, u * 0.4), Offset(-u * 0.2, -u * 0.8), Offset(u * 0.35, u * 0.15), Offset(u * 0.95, -u * 0.35)].map((o) => c + o).toList();
        for (var i = 0; i < 3; i++) {
          canvas.drawLine(pts[i], pts[i + 1], Paint()..color = fg..strokeWidth = s * 0.025);
        }
        for (final p in pts) {
          canvas.drawCircle(p, s * 0.045, fill);
        }
    }
  }

  Path _field(double s, Offset c) {
    final r = s / 2;
    return switch (field) {
      0 => Path()..addOval(Rect.fromCircle(center: c, radius: r)),
      1 => Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCircle(center: c, radius: r * 0.92), Radius.circular(s * 0.16))),
      2 => _polygon(c, 6, r, -math.pi / 2),
      3 => Path()
        ..moveTo(c.dx - r * 0.86, c.dy - r * 0.92)..lineTo(c.dx + r * 0.86, c.dy - r * 0.92)..lineTo(c.dx + r * 0.86, c.dy + r * 0.1)
        ..quadraticBezierTo(c.dx + r * 0.8, c.dy + r * 0.72, c.dx, c.dy + r)..quadraticBezierTo(c.dx - r * 0.8, c.dy + r * 0.72, c.dx - r * 0.86, c.dy + r * 0.1)..close(),
      4 => _polygon(c, 8, r, math.pi / 8),
      _ => Path()..addRRect(RRect.fromRectAndCorners(Rect.fromCircle(center: c, radius: r * 0.92), topLeft: Radius.circular(r), topRight: Radius.circular(r))),
    };
  }

  static Path _polygon(Offset c, int n, double r, double start) =>
      Path()..addPolygon([for (var i = 0; i < n; i++) c + Offset.fromDirection(start + i * 2 * math.pi / n, r)], true);

  static Path _star(Offset c, int n, double outer, double inner) => Path()
    ..addPolygon([for (var i = 0; i < n * 2; i++) c + Offset.fromDirection(-math.pi / 2 + i * math.pi / n, i.isEven ? outer : inner)], true);

  @override
  bool shouldRepaint(_EmblemPainter o) => o.field != field || o.mark != mark || o.tone != tone;
}

/// Personal avatars are initials on a seeded ground, distinct in shape from civilization emblems.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.seed, required this.name, this.size = 40});
  final int seed;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final rnd = SeededRandom(seed);
    const grounds = [Color(0xFF3F6F61), Color(0xFF86683A), Color(0xFF3F657F), Color(0xFF8A5344), Color(0xFF5B5A7C), Color(0xFF5F6E40)];
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty ? '' : (words.length == 1 ? words.first.characters.take(1) : words.first.characters.take(1) + words.last.characters.take(1)).toString().toUpperCase();
    final base = grounds[rnd.below(grounds.length)];
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: base,
        ),
        child: Text(initials, textScaler: TextScaler.noScaling, style: Type.smallStrong.copyWith(fontSize: size * 0.36, height: 1)),
      ),
    );
  }
}

enum NavGlyph { home, universe, signal, exchange, identity }

/// The five navigation symbols, drawn to one grid and stroke.
class NavIcon extends StatelessWidget {
  const NavIcon(this.glyph, {super.key, required this.selected});
  final NavGlyph glyph;
  final bool selected;
  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size.square(24), painter: _NavPainter(glyph, selected ? Tone.text : Tone.textFaint, selected));
}

class _NavPainter extends CustomPainter {
  _NavPainter(this.glyph, this.color, this.selected);
  final NavGlyph glyph;
  final Color color;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final l = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = selected ? 2 : 1.6..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    final f = Paint()..color = color;
    const c = Offset(12, 12);
    switch (glyph) {
      case NavGlyph.home: // A dome on its horizon
        canvas.drawArc(Rect.fromCircle(center: const Offset(12, 17), radius: 8), math.pi, math.pi, false, l);
        canvas.drawLine(const Offset(2.5, 17), const Offset(21.5, 17), l);
        canvas.drawLine(const Offset(12, 9), const Offset(12, 5), l);
      case NavGlyph.universe:
        canvas.drawCircle(c, 3.2, selected ? f : l);
        canvas.save();
        canvas.translate(12, 12);
        canvas.rotate(-0.5);
        canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 21, height: 8.5), l);
        canvas.restore();
      case NavGlyph.signal:
        canvas.drawCircle(const Offset(5.5, 18.5), 1.8, f);
        for (final r in const [7.0, 12.5]) {
          canvas.drawArc(Rect.fromCircle(center: const Offset(5.5, 18.5), radius: r), -math.pi / 2, math.pi / 2, false, l);
        }
      case NavGlyph.exchange:
        canvas.drawPath(Path()..moveTo(4, 8.5)..lineTo(19.5, 8.5)..moveTo(15.5, 4.5)..lineTo(19.5, 8.5)..moveTo(20, 15.5)..lineTo(4.5, 15.5)..moveTo(8.5, 19.5)..lineTo(4.5, 15.5), l);
      case NavGlyph.identity:
        canvas.drawCircle(const Offset(12, 8), 3.8, selected ? f : l);
        canvas.drawArc(Rect.fromCircle(center: const Offset(12, 21), radius: 7.6), math.pi * 1.08, math.pi * 0.84, false, l);
    }
  }

  @override
  bool shouldRepaint(_NavPainter o) => o.color != color || o.selected != selected;
}
