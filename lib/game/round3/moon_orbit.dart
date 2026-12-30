/// Чистая геометрия Луны раунда 3 (US-03, issue #6), без UI.
///
/// Нормированная система координат поля: высота поля = 1, ширина = [aspect],
/// ось y направлена вниз. Класс описывает только движение Луны по круговой
/// орбите вокруг Земли, её появление из-за края поля во время стартовой
/// заставки и непрозрачность голубой дуги гравитационной связки — вся
/// отрисовка и игровые последствия (урон, кратер, звёзды) живут вне этого
/// файла.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../onboarding/round_scenarios.dart';

/// Геометрия Луны раунда 3: орбита, радиусы и заставка появления.
///
/// Радиус орбиты оставляет зазор до Земли (её радиус около 0.253 * scale),
/// поэтому Луна при сближении не пересекает Землю: центр спутника ходит по
/// окружности [orbitRadius], а сам диск Луны заканчивается на
/// [orbitRadius] + [moonRadius], что всё ещё дальше поверхности планеты.
class MoonOrbit {
  MoonOrbit({required this.aspect, this.introSec = 4});

  /// Ширина поля в единицах высоты (высота поля = 1).
  final double aspect;

  /// Длительность стартовой заставки появления Луны, секунды.
  final double introSec;

  /// Радиус диска Луны в долях [scale].
  static const double moonRadiusFactor = 0.05;

  /// Радиус круговой орбиты Луны в долях [scale]: зазор до Земли
  /// (радиус ~0.253 * scale) сохраняется на всём обороте.
  static const double orbitRadiusFactor = 0.40;

  /// Радиус захвата в долях [scale]: на этом расстоянии от центра Земли
  /// Луна «цепляется» за гравитацию в конце первой половины заставки.
  static const double captureRadiusFactor = 0.36;

  /// Полный период обращения Луны по орбите, секунды.
  static const double periodSec = 16;

  /// Угловая скорость обращения, рад/с (полный оборот за [periodSec]).
  static const double angularSpeed = 2 * math.pi / periodSec;

  /// Гравитационный параметр Луны (ед. поля³/с²): на дистанции порядка
  /// радиуса орбиты заметно искривляет траекторию астероида в сторону
  /// спутника, не срывая пролёт в мгновенное падение.
  static const double moonMu = 0.002;

  /// Момент встречи с демонстрационным астероидом в правой точке орбиты,
  /// секунды от старта раунда (заставка уже отыграна).
  static const double demoMeetSec = 2.27;

  /// Стартовый угол орбиты: за [demoMeetSec] до правой точки орбиты,
  /// чтобы демонстрационный астероид встретил Луну в нужном месте.
  static const double startAngle = -angularSpeed * demoMeetSec;

  /// Масштаб единиц поля: минимум из [aspect] и 1.0 (высота поля = 1).
  double get scale => math.min(aspect, 1.0);

  /// Центр системы Земля–Луна: середина поля по ширине, половина высоты.
  Offset get center => Offset(aspect / 2, 0.5);

  /// Радиус диска Луны в единицах поля.
  double get moonRadius => moonRadiusFactor * scale;

  /// Радиус круговой орбиты Луны в единицах поля: оставляет зазор до Земли
  /// (её радиус около 0.253 * scale), Луна не пересекает планету.
  double get orbitRadius => orbitRadiusFactor * scale;

  /// Радиус захвата в единицах поля: на этой дистанции от центра Земли
  /// Луна выходит на круговую орбиту в середине заставки.
  double get captureRadius => captureRadiusFactor * scale;

  /// Радиус входа в единицах поля: половина диагонали поля плюс радиус
  /// Луны — в начале заставки диск Луны целиком за краем поля и не виден.
  double get entryRadius => math.sqrt(aspect * aspect + 1) / 2 + moonRadius;

  /// Положение Луны на круговой орбите в момент [roundElapsed] секунд
  /// от старта раунда (после заставки). Угол считается напрямую из
  /// времени, без накопления ошибки.
  Offset orbitPosition(double roundElapsed) {
    final a = startAngle + angularSpeed * roundElapsed;
    return center + Offset(math.cos(a), math.sin(a)) * orbitRadius;
  }

  /// Положение Луны во время стартовой заставки в момент [introElapsed]
  /// секунд от её начала.
  ///
  /// Первая половина: Луна влетает из-за края поля ([entryRadius]) до
  /// радиуса захвата ([captureRadius]); вторая половина: от радиуса
  /// захвата до круговой орбиты ([orbitRadius]). В конце заставки угол
  /// равен [startAngle], а угловая скорость непрерывна с [orbitPosition],
  /// поэтому стык заставки и орбиты не даёт рывка.
  Offset introPosition(double introElapsed) {
    if (introSec <= 0) return orbitPosition(0);
    final t = introElapsed.clamp(0.0, introSec);
    final a = startAngle + angularSpeed * (t - introSec);
    final half = introSec / 2;
    final radius = t < half
        ? _lerp(entryRadius, captureRadius, _smoothstep(t / half))
        : _lerp(captureRadius, orbitRadius, _smoothstep((t - half) / half));
    return center + Offset(math.cos(a), math.sin(a)) * radius;
  }

  /// Непрозрачность голубой дуги гравитационной связки в момент
  /// [introElapsed] секунд от начала заставки.
  ///
  /// Окно берётся из [RoundScenarios.roundThreeIntro] по элементу с
  /// [OnboardingBeat.gravityLinkArc]; вне его интервала дуга не видна
  /// (0.0), внутри — полупрозрачная синусоида по доле интервала,
  /// ограниченная диапазоном 0..1.
  double linkArcOpacity(double introElapsed) {
    final beats = RoundScenarios.roundThreeIntro;
    for (final beat in beats) {
      if (beat.beat != OnboardingBeat.gravityLinkArc) continue;
      final startSec = beat.start.inMicroseconds / 1e6;
      final endSec = beat.end!.inMicroseconds / 1e6;
      if (introElapsed < startSec || introElapsed > endSec) return 0.0;
      final p = (introElapsed - startSec) / (endSec - startSec);
      return (math.sin(math.pi * p)).clamp(0.0, 1.0);
    }
    return 0.0;
  }

  /// Гладкий шаг: 0 при x <= 0, 1 при x >= 1, S-образный переход между ними.
  static double _smoothstep(double x) {
    final t = x.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// Линейная интерполяция между [a] и [b] с долей [t] (0..1).
  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}
