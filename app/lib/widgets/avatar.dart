import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/writer_level.dart';
import '../theme/tokens.dart';

/// Round profile photo. Without a photo, or while it loads, or if it fails,
/// it shows the writer's own brush mark: the strokes of the ㅅ symbol, drawn
/// a little differently for each person from [seed], with one stroke more at
/// each early level.
///
/// [level] adds the seal from 나무 on, and [lastPostAt] the recent-writing
/// ring. Both are left out below 28 px, where they would not read. A null
/// [level] (a person seen without their level, such as in search) draws the
/// full mark without a seal.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.seed, this.size = 40, this.label, this.photoUrl, this.level, this.lastPostAt});

  /// The person's id, so the same person always gets the same mark.
  final String seed;
  final String? photoUrl;
  final double size;
  final String? label;
  final int? level;
  final DateTime? lastPostAt;

  @override
  Widget build(BuildContext context) {
    final decorated = size >= 28;
    final ring = decorated ? recentWriting(lastPostAt, DateTime.now()) : RecentWriting.none;
    final seal = decorated && (level ?? 0) >= sealLevel ? (level! >= maxLevel ? 2 : 1) : 0;
    final mark = CustomPaint(
      size: Size.square(size),
      painter: BrushMarkPainter(seed: seed, level: level),
    );
    return Semantics(
      label: label,
      image: true,
      child: ExcludeSemantics(
        child: CustomPaint(
          // The ring and seal sit around and over the face without changing
          // its size, so rows keep their layout.
          foregroundPainter: _DecorationPainter(ring: ring, seal: seal),
          child: SizedBox.square(
            dimension: size,
            child: ClipOval(
              child: photoUrl == null
                  ? mark
                  : Image(
                      image: ResizeImage(
                        _provider(photoUrl!),
                        width: (size * MediaQuery.devicePixelRatioOf(context)).round(),
                      ),
                      width: size,
                      height: size,
                      fit: BoxFit.cover,
                      frameBuilder: (context, child, frame, sync) => frame == null && !sync ? mark : child,
                      errorBuilder: (context, error, stack) => mark,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Photos from the server are URLs; the demo backend keeps them as data URLs.
ImageProvider _provider(String url) =>
    url.startsWith('data:') ? MemoryImage(UriData.parse(url).contentAsBytes()) : NetworkImage(url);

/// Background and stroke colors for the mark, light and dark.
const _lightTones = [
  (Color(0xFFE9E1D5), Color(0xFF3B4A42)),
  (Color(0xFFE4DDD2), Color(0xFF6E5B4B)),
  (Color(0xFFDCE3DD), Color(0xFF3B4A42)),
  (Color(0xFFEFE4DA), Color(0xFF8A5A44)),
  (Color(0xFFE2E6EA), Color(0xFF4A5563)),
  (Color(0xFFEDE6DC), Color(0xFF6E5B4B)),
];
const _darkTones = [
  (Color(0xFF26302B), Color(0xFFC9D3CC)),
  (Color(0xFF2E2822), Color(0xFFD9CBB8)),
  (Color(0xFF232A26), Color(0xFFB7C6BB)),
  (Color(0xFF33261F), Color(0xFFE3B9A3)),
  (Color(0xFF252A30), Color(0xFFBCC6D2)),
  (Color(0xFF2C2620), Color(0xFFD6C7B2)),
];

/// FNV-1a over the UTF-16 code units: the same number on every platform,
/// unlike [String.hashCode].
int stableHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}

/// The shape of one person's mark on a 64 x 64 grid, centered.
class BrushMark {
  BrushMark._(this.strokes, this.faint, this.dot, this.tone);

  /// Full strokes, each a cubic curve as four points.
  final List<List<Offset>> strokes;

  /// The lighter third stroke from 줄기 on, a quadratic curve as three points.
  final List<Offset>? faint;
  final Offset dot;
  final int tone;

  factory BrushMark.of(String seed, int? level) {
    final h = stableHash(seed);
    var x = h == 0 ? 1 : h;
    double next() {
      x ^= (x << 13) & 0xFFFFFFFF;
      x ^= x >> 17;
      x ^= (x << 5) & 0xFFFFFFFF;
      return x / 4294967296;
    }

    final strokesShown = level == null ? 2 : (level >= 2 ? 2 : 1);
    final tilt = (next() - .5) * 16 * math.pi / 180;
    final mirror = next() < .35;
    final first = [
      Offset(33 + next() * 4, 12 + next() * 4),
      Offset(32 + next() * 3, 27 + next() * 3),
      Offset(26 + next() * 3, 40 + next() * 3),
      Offset(15 + next() * 4, 50 + next() * 3),
    ];
    final second = [
      Offset(31 + next() * 2, 31 + next() * 3),
      Offset(36 + next() * 3, 41 + next() * 3),
      Offset(43 + next() * 3, 47 + next() * 2),
      Offset(50 + next() * 3, 50 + next() * 3),
    ];
    final y = 20 + next() * 4;
    final third = [Offset(17 + next() * 3, y + 6), Offset(22 + next() * 3, y - 2), Offset(27 + next() * 2, y + 1)];
    final dot = Offset(44 + next() * 6, 15 + next() * 5);

    // Mirror, then tilt about the middle of the grid.
    Offset place(Offset p) {
      final q = mirror ? Offset(64 - p.dx, p.dy) : p;
      final dx = q.dx - 32, dy = q.dy - 32;
      return Offset(32 + dx * math.cos(tilt) - dy * math.sin(tilt), 32 + dx * math.sin(tilt) + dy * math.cos(tilt));
    }

    final strokes = [first, if (strokesShown >= 2) second].map((s) => s.map(place).toList()).toList();
    final faint = (level ?? 0) >= 3 ? third.map(place).toList() : null;
    final placedDot = place(dot);

    // Center the whole mark, strokes and dot, in the circle.
    var minX = placedDot.dx, maxX = placedDot.dx, minY = placedDot.dy, maxY = placedDot.dy;
    void take(Offset p) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }

    for (final s in strokes) {
      for (var i = 0; i <= 24; i++) {
        take(_cubic(s, i / 24));
      }
    }
    if (faint != null) {
      for (var i = 0; i <= 12; i++) {
        take(_quad(faint, i / 12));
      }
    }
    final shift = Offset(32 - (minX + maxX) / 2, 33 - (minY + maxY) / 2);
    List<Offset> moved(List<Offset> s) => s.map((p) => p + shift).toList();
    return BrushMark._(strokes.map(moved).toList(), faint == null ? null : moved(faint), placedDot + shift, h % 6);
  }

  static Offset _cubic(List<Offset> p, double t) {
    final u = 1 - t;
    return p[0] * (u * u * u) + p[1] * (3 * u * u * t) + p[2] * (3 * u * t * t) + p[3] * (t * t * t);
  }

  static Offset _quad(List<Offset> p, double t) {
    final u = 1 - t;
    return p[0] * (u * u) + p[1] * (2 * u * t) + p[2] * (t * t);
  }

  /// The middle of everything drawn, for tests.
  Rect get bounds {
    final pts = <Offset>[dot];
    for (final s in strokes) {
      for (var i = 0; i <= 24; i++) {
        pts.add(_cubic(s, i / 24));
      }
    }
    if (faint != null) {
      for (var i = 0; i <= 12; i++) {
        pts.add(_quad(faint!, i / 12));
      }
    }
    return Rect.fromPoints(
      Offset(pts.map((p) => p.dx).reduce(math.min), pts.map((p) => p.dy).reduce(math.min)),
      Offset(pts.map((p) => p.dx).reduce(math.max), pts.map((p) => p.dy).reduce(math.max)),
    );
  }
}

/// The face without a photo: a tone and the person's brush mark.
class BrushMarkPainter extends CustomPainter {
  BrushMarkPainter({required this.seed, required this.level})
    : mark = BrushMark.of(seed, level),
      dark = SgColors.isDark;

  final String seed;
  final int? level;
  final BrushMark mark;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final (bg, ink) = (dark ? _darkTones : _lightTones)[mark.tone];
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    canvas.scale(size.width / 64, size.height / 64);
    final width = (level ?? 0) >= 3 ? 6.2 : 5.6;
    final pen = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    for (final s in mark.strokes) {
      canvas.drawPath(
        Path()
          ..moveTo(s[0].dx, s[0].dy)
          ..cubicTo(s[1].dx, s[1].dy, s[2].dx, s[2].dy, s[3].dx, s[3].dy),
        pen,
      );
    }
    final f = mark.faint;
    if (f != null) {
      canvas.drawPath(
        Path()
          ..moveTo(f[0].dx, f[0].dy)
          ..quadraticBezierTo(f[1].dx, f[1].dy, f[2].dx, f[2].dy),
        pen
          ..color = ink.withValues(alpha: .45)
          ..strokeWidth = width * .7,
      );
    }
    canvas.drawCircle(mark.dot, 3.4, Paint()..color = SgColors.accent);
  }

  @override
  bool shouldRepaint(BrushMarkPainter old) => old.seed != seed || old.level != level || old.dark != dark;
}

/// The recent-writing ring around the face and the seal at its lower right.
class _DecorationPainter extends CustomPainter {
  _DecorationPainter({required this.ring, required this.seal}) : dark = SgColors.isDark;

  final RecentWriting ring;

  /// 0 none, 1 seal, 2 double seal.
  final int seal;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final center = size.center(Offset.zero);
    if (ring != RecentWriting.none) {
      final r = s / 2 + s * .07;
      final pen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ring == RecentWriting.today ? math.max(1.5, s * .045) : math.max(1, s * .03)
        ..color = ring == RecentWriting.today ? SgColors.accent : SgColors.accent.withValues(alpha: .4);
      if (ring == RecentWriting.today) {
        canvas.drawCircle(center, r, pen);
      } else {
        // Dashes around the circle.
        const dashes = 22;
        final sweep = 2 * math.pi / dashes;
        for (var i = 0; i < dashes; i++) {
          canvas.drawArc(Rect.fromCircle(center: center, radius: r), i * sweep, sweep * .55, false, pen);
        }
      }
    }
    if (seal > 0) _paintSeal(canvas, s);
  }

  void _paintSeal(Canvas canvas, double s) {
    final side = s * .3;
    final origin = Offset(s - side * .78, s - side * .78);
    canvas.save();
    canvas.translate(origin.dx + side / 2, origin.dy + side / 2);
    canvas.rotate(-6 * math.pi / 180);
    final box = Rect.fromCenter(center: Offset.zero, width: side, height: side);
    // A gap in the page color so the seal reads over a photo.
    canvas.drawRRect(
      RRect.fromRectAndRadius(box.inflate(side * .07), Radius.circular(side * .3)),
      Paint()..color = SgColors.surface,
    );
    canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(side * .23)), Paint()..color = SgColors.accent);
    if (seal == 2) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(box.deflate(side * .11), Radius.circular(side * .15)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(.8, side * .055)
          ..color = SgColors.onAccent,
      );
    }
    // The ㅅ symbol in white.
    final k = side * .72 / 64;
    canvas.scale(k);
    canvas.translate(-32, -32);
    final pen = Paint()
      ..color = SgColors.onAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(34, 9)
        ..cubicTo(33, 27, 25, 43, 11, 55),
      pen,
    );
    canvas.drawPath(
      Path()
        ..moveTo(30.5, 30)
        ..cubicTo(36, 42, 45, 50, 54, 55),
      pen,
    );
    canvas.drawCircle(const Offset(47, 14), 4.4, Paint()..color = SgColors.onAccent);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DecorationPainter old) => old.ring != ring || old.seal != seal || old.dark != dark;
}
