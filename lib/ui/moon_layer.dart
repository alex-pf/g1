/// Слой Луны раунда 3 (US-03, issue #6): заставка появления, гравитационная
/// связка, диск спутника со следами ударов и взрывы попаданий.
///
/// Рисуется поверх поля на весь игровой field (Positioned.fill). Родитель
/// перестраивает слой каждый кадр (Ticker → notify контроллера), поэтому
/// анимация заставки, кратеров и вспышек идёт за счёт перерисовки.
/// Импорты по задаче: dart:math, package:material_ui (не flutter/material),
/// контроллер раунда 3 из ../game/round3/.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:material_ui/material_ui.dart';

import '../game/round3/round_three_controller.dart';

/// Слой Луны: диск спутника, дуга гравитационной связки во время заставки,
/// кратеры от попаданий ([PlanetEvent.isMoonImpact]) и взрывы
/// ([ImpactExplosion]) на Луне и на поле.
///
/// Неизменяемый экземпляр виджета: перерисовка идёт только за счёт
/// repaint: controller в [_MoonPainter] (обязательное требование US-03).
class MoonLayer extends StatelessWidget {
  const MoonLayer({super.key, required this.controller});

  final RoundThreeController controller;

  /// Цвет кратера на поверхности Луны: тёмный пепельный тон, непрозрачный.
  static const Color craterColor = Color(0xFF3A3A44);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _MoonPainter(controller),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MoonPainter extends CustomPainter {
  _MoonPainter(this.controller) : super(repaint: controller);

  final RoundThreeController controller;

  @override
  void paint(Canvas canvas, Size size) {
    if (!controller.isAttached) return;
    final unit = size.height;
    Offset toPx(Offset p) => Offset(p.dx * unit, p.dy * unit);

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final moon = controller.moonPosition * unit;
    final r = controller.orbit.moonRadius * unit;

    _paintLinkArc(canvas, toPx, moon, r, unit);
    _paintHalo(canvas, moon, r);
    _paintDisc(canvas, moon, r);
    _paintCraters(canvas, moon, r, unit);
    _paintExplosions(canvas, toPx, moon, unit);

    canvas.restore();
  }

  /// 1. Дуга гравитационной связки: только во время заставки, пока
  /// opacity > 0. Квадратичная Безье от центра Земли к Луне, контрольная
  /// точка — середина, смещённая по нормали на 0.15 длины дуги.
  void _paintLinkArc(
    Canvas canvas,
    Offset Function(Offset) toPx,
    Offset moon,
    double r,
    double unit,
  ) {
    if (!controller.isIntro) return;
    final opacity = controller.orbit.linkArcOpacity(controller.introElapsed);
    if (opacity <= 0) return;
    final earth = toPx(controller.orbit.center);
    final mid = (earth + moon) * 0.5;
    final normal = (moon - earth).direction + math.pi / 2;
    final length = (moon - earth).distance;
    final control = mid + Offset(math.cos(normal), math.sin(normal)) * length * 0.15;
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF7EC8FF).withValues(alpha: opacity);
    final path = Path()..moveTo(earth.dx, earth.dy);
    path.quadraticBezierTo(control.dx, control.dy, moon.dx, moon.dy);
    canvas.drawPath(path, arcPaint);
    // Широкая размытая подложка той же кривой.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF7EC8FF).withValues(alpha: 0.35 * opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
  }

  /// 2. Слабый ореол вокруг диска Луны: голубой круг r * 1.5, размытие 8.
  void _paintHalo(Canvas canvas, Offset moon, double r) {
    canvas.drawCircle(
      moon,
      r * 1.5,
      Paint()
        ..color = const Color(0xFFBFD4FF).withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
  }

  /// 3. Диск Луны: радиальный градиент от светлого к серому (освещение
  /// слева-сверху) и тонкий контур. Вокруг оси Луна не вращается.
  void _paintDisc(Canvas canvas, Offset moon, double r) {
    canvas.drawCircle(
      moon,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          colors: const <Color>[Color(0xFFE4E6EC), Color(0xFF8A8F9C)],
        ).createShader(Rect.fromCircle(center: moon, radius: r)),
    );
    canvas.drawCircle(
      moon,
      r,
      Paint()
        ..color = const Color(0xFF6B707C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  /// 4. Следы ударов: для каждого события [PlanetEvent.isMoonImpact] —
  /// 7 светлых лучей выброса, непрозрачный кратер цветом [MoonLayer.craterColor]
  /// (без изменения alpha), светлая кромка и полупрозрачная размытая пыль,
  /// слегка дрейфующая по фазе [RoundThreeController.roundElapsed].
  /// Кратеры остаются навсегда и движутся вместе с Луной.
  void _paintCraters(Canvas canvas, Offset moon, double r, double unit) {
    for (final e in controller.health.events) {
      if (!e.isMoonImpact) continue;
      final p = moon + e.position * r * 0.7;
      // Лучи выброса: от r * 0.2 до r * 0.45 под равными углами.
      final rayPaint = Paint()
        ..color = const Color(0xFFF2F3F7).withValues(alpha: 0.6)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 7; i++) {
        final a = i * 2 * math.pi / 7;
        final dir = Offset(math.cos(a), math.sin(a));
        canvas.drawLine(
          p + dir * r * 0.2,
          p + dir * r * 0.45,
          rayPaint,
        );
      }
      // Непрозрачный кратер: ровно craterColor, без изменения alpha.
      canvas.drawCircle(p, r * 0.22, Paint()..color = MoonLayer.craterColor);
      // Светлая кромка кратера.
      canvas.drawCircle(
        p,
        r * 0.22,
        Paint()
          ..color = const Color(0xFFE6E8EE).withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      // Полупрозрачная размытая пыль над кратером, дрейф по фазе раунда.
      final drift = Offset(
        math.cos(controller.roundElapsed * 0.7 + e.position.dx * 3),
        math.sin(controller.roundElapsed * 0.5 + e.position.dy * 3),
      ) *
          r *
          0.06;
      canvas.drawCircle(
        p + drift,
        r * 0.3,
        Paint()
          ..color = const Color(0xFFB8B4AC).withValues(alpha: 0.3)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
  }

  /// 5. Взрывы: белая размытая вспышка, оранжевый огненный шар,
  /// расходящееся кольцо и 8 искр-линий. Alpha всех частей умножается
  /// на fade = 1 - progress. Центр — от центра Луны ([onMoon]) или поля.
  void _paintExplosions(
    Canvas canvas,
    Offset Function(Offset) toPx,
    Offset moon,
    double unit,
  ) {
    for (final x in controller.explosions) {
      final center = x.onMoon ? moon + x.offset * unit : toPx(x.offset);
      final t = x.progress;
      final fade = 1 - t;
      // Белая размытая вспышка.
      canvas.drawCircle(
        center,
        unit * 0.03 * (1 + t),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.9 * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      // Оранжевый огненный шар.
      canvas.drawCircle(
        center,
        unit * (0.02 + 0.04 * t),
        Paint()
          ..color = const Color(0xFFFF8C2E).withValues(alpha: 0.85 * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      // Расходящееся кольцо.
      canvas.drawCircle(
        center,
        unit * (0.03 + 0.08 * t),
        Paint()
          ..color = const Color(0xFFFFE08A).withValues(alpha: 0.75 * fade)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * fade + 0.5,
      );
      // 8 искр-линий в стороны от центра взрыва.
      final sparkPaint = Paint()
        ..color = const Color(0xFFFFF3C4).withValues(alpha: 0.8 * fade)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 8; i++) {
        final a = i * math.pi / 4 + 0.3;
        final dir = Offset(math.cos(a), math.sin(a));
        final from = center + dir * unit * 0.012;
        final to = center + dir * unit * (0.02 + 0.055 * t);
        canvas.drawLine(from, to, sparkPaint);
      }
    }
  }

  @override
  // Контроллер мутирует каждый кадр (Ticker → notify), неизменный виджет
  // перерисовывается только за счёт repaint: controller в конструкторе.
  bool shouldRepaint(_MoonPainter oldDelegate) => true;
}
