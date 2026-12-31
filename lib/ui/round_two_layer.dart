/// Отрисовка астероидов и эффектов раундов 2 и 4 (US-02, issue #5).
///
/// Слой поверх поля: 2–4 скальных полигона с вращением (фаза вращения —
/// индивидуальная, чтобы объекты не крутились синхронно), пунктирный
/// след каждого астероида и вспышки отбиваний (лёгкая версия «резкого
/// удара» из docs/vfx-sfx.md). Также рисует объекты раунда 4: хрупкого
/// гиганта, его осколки и кокон ведения.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../game/pacing/threat_type.dart';
import '../game/round2/round_two_controller.dart';

/// Слой астероидов: рисуется на весь игровой field (Positioned.fill).
///
/// Родитель перестраивает слой каждый кадр (Ticker → notify контроллера),
/// поэтому анимация вращения и вспышек идёт за счёт перерисовки.
class RoundTwoLayer extends StatelessWidget {
  const RoundTwoLayer({super.key, required this.controller});

  final RoundTwoController controller;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _RoundTwoPainter(controller),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _RoundTwoPainter extends CustomPainter {
  _RoundTwoPainter(this.controller);

  final RoundTwoController controller;

  /// Вершины скального полигона (детерминированная «каменная» форма,
  /// радиусы в долях радиуса астероида).
  static const List<double> _rockRadii = <double>[
    1.0, 0.82, 0.95, 0.78, 1.0, 0.86, 0.92, 0.8, 0.97,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (!controller.isAttached) return;
    // Поле: высота = 1.0 → пикселей в единице поля = высота экрана.
    final unit = size.height;
    Offset toPx(Offset p) => Offset(p.dx * unit, p.dy * unit);

    for (var i = 0; i < controller.asteroids.length; i++) {
      final tracked = controller.asteroids[i];
      _paintTrail(canvas, toPx, tracked.trail);
      if (controller.state == RoundState.playing) {
        final center = toPx(tracked.sim.position);
        final radius = tracked.sim.asteroidRadius * unit;
        // Индивидуальная фаза вращения: объекты не крутятся синхронно.
        final angle = tracked.sim.elapsed * 1.4 + i * 1.7;
        switch (tracked.type) {
          case ThreatType.giant:
            _paintGiant(
              canvas,
              center,
              radius,
              angle,
              tracked.sim.elapsed,
              guided: controller.isGuided(tracked),
            );
          case ThreatType.giantFragment:
            _paintFragment(canvas, center, radius, angle);
          case ThreatType.escapeCapsule:
            _paintCapsule(
              canvas,
              center,
              radius,
              tracked.sim.velocity.direction,
              tracked.sim.elapsed,
              guided: controller.isGuided(tracked),
            );
          default:
            _paintAsteroid(canvas, center, radius, angle);
        }
      }
    }
    _paintFlashes(canvas, toPx, unit);
  }

  /// Пунктирный след траектории: точки за шаг, разрыв (`null`) на
  /// переходе через край, чтобы след не «прочёсывал» экран.
  void _paintTrail(
    Canvas canvas,
    Offset Function(Offset) toPx,
    List<Offset?> trail,
  ) {
    if (trail.length < 2) return;
    final paint = Paint()
      ..color = const Color(0xFF9FB6DA).withValues(alpha: 0.45)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    Offset? prev;
    var dashPhase = 0.0;
    for (final point in trail) {
      if (point == null) {
        prev = null;
        dashPhase = 0;
        continue;
      }
      final current = toPx(point);
      if (prev != null) {
        dashPhase = _dashedLine(canvas, prev, current, paint, dashPhase);
      }
      prev = current;
    }
  }

  /// Рисует пунктир от [a] к [b]; возвращает фазу для стыковки штрихов
  /// между сегментами. Штрих 7 px, пропуск 7 px.
  double _dashedLine(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint,
    double startPhase,
  ) {
    const dash = 7.0;
    const gap = 7.0;
    final total = (b - a).distance;
    if (total < 1e-6) return startPhase;
    final dir = (b - a) / total;
    var t = -startPhase;
    while (t < total) {
      final from = math.max(t, 0.0);
      final to = math.min(t + dash, total);
      if (to > from) {
        canvas.drawLine(a + dir * from, a + dir * to, paint);
      }
      t += dash + gap;
    }
    final tail = total - (t - dash - gap);
    return tail < dash ? tail : tail % (dash + gap);
  }

  /// Скальный полигон астероида/гиганта/осколка с вращением.
  Path _rockPath(Offset center, double radius, double angle) {
    final path = Path();
    for (var i = 0; i < _rockRadii.length; i++) {
      final a = angle + i * 2 * math.pi / _rockRadii.length;
      final r = radius * _rockRadii[i];
      final p = center + Offset(math.cos(a), math.sin(a)) * r;
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    return path;
  }

  /// Скальный астероид: неправильный полигон с вращением, кратеры.
  void _paintAsteroid(Canvas canvas, Offset center, double radius, double angle) {
    final path = _rockPath(center, radius, angle);
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.4, -0.4),
          colors: const <Color>[Color(0xFF9C8E7E), Color(0xFF4E443B)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF2E2823)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    // Кратеры на теле (вращаются вместе с астероидом).
    final craterPaint = Paint()..color = const Color(0xFF38302A);
    for (final (double da, double dist, double rr) in <(double, double, double)>[
      (0.6, 0.42, 0.2),
      (2.5, 0.5, 0.14),
      (4.4, 0.36, 0.16),
    ]) {
      final p = center +
          Offset(math.cos(angle + da), math.sin(angle + da)) * radius * dist;
      canvas.drawCircle(p, radius * rr, craterPaint);
    }
  }

  /// Хрупкий гигант раунда 4: скальное тело со светящимися трещинами
  /// и (при ведении) голубым коконом.
  void _paintGiant(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
    double elapsed, {
    required bool guided,
  }) {
    if (guided) {
      // Голубой кокон ведения.
      canvas.drawCircle(
        center,
        radius * 1.25,
        Paint()
          ..color = const Color(0xFF7EC8FF).withValues(alpha: 0.22)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.drawCircle(
        center,
        radius * 1.2,
        Paint()
          ..color = const Color(0xFF7EC8FF).withValues(alpha: 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    // Тело гиганта.
    final path = _rockPath(center, radius, angle);
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.4, -0.4),
          colors: const <Color>[Color(0xFF8D8296), Color(0xFF3B3344)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF241E2B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Светящиеся трещины: пульсируют по времени.
    final pulse = 0.5 + 0.5 * math.sin(2 * math.pi * 0.8 * elapsed);
    for (var i = 0; i < 5; i++) {
      final a = angle + i * 2 * math.pi / 5;
      final crackPath = Path()
        ..moveTo(center.dx, center.dy)
        ..lineTo(
          center.dx + math.cos(a + 0.22) * radius * 0.35,
          center.dy + math.sin(a + 0.22) * radius * 0.35,
        )
        ..lineTo(
          center.dx + math.cos(a - 0.15) * radius * 0.6,
          center.dy + math.sin(a - 0.15) * radius * 0.6,
        )
        ..lineTo(
          center.dx + math.cos(a + 0.08) * radius * 0.78,
          center.dy + math.sin(a + 0.08) * radius * 0.78,
        );
      // Широкая подложка.
      canvas.drawPath(
        crackPath,
        Paint()
          ..color = const Color(0xFFFF7A1A)
              .withValues(alpha: 0.25 + 0.35 * pulse)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = radius * 0.14
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      // Тонкая светящаяся линия.
      canvas.drawPath(
        crackPath,
        Paint()
          ..color = const Color(0xFFFFC966)
              .withValues(alpha: 0.65 + 0.35 * pulse)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = radius * 0.045,
      );
    }
  }

  /// Осколок гиганта: светящийся скальный осколок с ореолом.
  void _paintFragment(
      Canvas canvas, Offset center, double radius, double angle) {
    // Ореол.
    canvas.drawCircle(
      center,
      radius * 1.5,
      Paint()
        ..color = const Color(0xFFFF6A00).withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    // Тело осколка.
    final path = _rockPath(center, radius, angle);
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.3),
          colors: const <Color>[
            Color(0xFFFFD27A),
            Color(0xFFE2571E),
            Color(0xFF5A1E10),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFFFB347)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  /// Спасательная капсула раунда 5: корпус, зелёный маячок и
  /// изумрудный кокон при ведении.
  void _paintCapsule(Canvas canvas, Offset center, double radius,
      double heading, double elapsed, {required bool guided}) {
    const emerald = Color(0xFF34D399);
    const beacon = Color(0xFF4ADE80);
    final outline = Paint()
      ..color = const Color(0xFF41546A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    if (guided) {
      canvas.drawCircle(center, radius * 1.4, Paint()
        ..color = emerald.withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
      canvas.drawCircle(center, radius * 1.35, Paint()
        ..color = emerald.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5);
    }
    final pulse = 0.5 + 0.5 * math.sin(2 * math.pi * 1.2 * elapsed);
    canvas.drawCircle(center, radius * (1.1 + 0.25 * pulse), Paint()
      ..color = beacon.withValues(alpha: 0.2 + 0.25 * pulse)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(heading);
    final rect = Rect.fromCenter(
        center: Offset.zero, width: radius * 2, height: radius * 1.2);
    final body = RRect.fromRectAndRadius(rect, Radius.circular(radius * 0.6));
    canvas.drawRRect(body, Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFFF4F7FB), Color(0xFF8FA3B8)],
      ).createShader(rect));
    canvas.drawRRect(body, outline);
    final window = Offset(radius * 0.4, 0);
    canvas.drawCircle(
        window, radius * 0.26, Paint()..color = const Color(0xFF7EC8FF));
    canvas.drawCircle(window, radius * 0.26, outline);
    canvas.drawCircle(Offset(-radius * 0.35, 0), radius * 0.2,
        Paint()..color = beacon.withValues(alpha: 0.6 + 0.4 * pulse));
    canvas.restore();
  }

  /// Вспышки отбивания: белая вспышка в точке контакта и сноп искр
  /// (лёгкая версия «резкого удара», docs/vfx-sfx.md, строка 1).
  void _paintFlashes(Canvas canvas, Offset Function(Offset) toPx, double unit) {
    for (final flash in controller.flashes) {
      final center = toPx(flash.position);
      final t = flash.progress;
      final fade = 1 - t;
      // Белая вспышка, расходящееся кольцо.
      canvas.drawCircle(
        center,
        unit * 0.02 * (1 + t),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.9 * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(
        center,
        unit * (0.02 + 0.07 * t),
        Paint()
          ..color = const Color(0xFFFFE08A).withValues(alpha: 0.7 * fade)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * fade + 0.5,
      );
      // Сноп мелких искр в стороны от точки контакта.
      final sparkPaint = Paint()
        ..color = const Color(0xFFFFF3C4).withValues(alpha: 0.85 * fade)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 6; i++) {
        final a = i * math.pi / 3 + 0.35;
        final dir = Offset(math.cos(a), math.sin(a));
        final from = center + dir * unit * 0.012;
        final to = center + dir * unit * (0.02 + 0.055 * t);
        canvas.drawLine(from, to, sparkPaint);
      }
    }
  }

  @override
  // Контроллер мутирует каждый кадр (Ticker → notify), а слой
  // перестраивается родителем — перерисовываем всегда.
  bool shouldRepaint(_RoundTwoPainter oldDelegate) => true;
}
