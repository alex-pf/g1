/// Контроллер раунда 3 «Появление Луны» (US-03, issue #6).
///
/// Поверх [RoundTwoController] добавляет три механики:
/// 1) стартовую заставку выхода Луны на орбиту Земли ([isIntro],
///    [moonPosition] во время заставки читается из [MoonOrbit.introPosition]);
/// 2) гравитационное влияние Луны ([extraGravity] — [GravityWell] на
///    позиции спутника, искривляет траектории астероидов в его сторону);
/// 3) уязвимость Луны: попадание астероида ([resolveExtraImpact]) —
///    взрыв [ImpactExplosion], −1 звезда из общего пула жизней
///    ([PlanetHealth.applyMoonImpact]) и след удара на поверхности.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import '../health/planet_health.dart';
import '../pacing/round_pacing.dart';
import '../pacing/rounds.dart';
import '../round1/asteroid_sim.dart';
import '../round2/round_two_controller.dart';
import 'moon_orbit.dart';

export '../round2/round_two_controller.dart';

/// Взрыв от удара: кратер на Луне или вспышка на поле.
///
/// [offset] при [onMoon] == true отсчитывается от центра Луны
/// (единичный вектор точки удара, масштабированный радиусом Луны),
/// иначе — абсолютная точка поля. Возраст [age] растёт от 0 до
/// [durationSec], после чего взрыв удаляется.
class ImpactExplosion {
  const ImpactExplosion({
    required this.offset,
    required this.onMoon,
    double age = 0,
  }) : age = age;

  /// Точка взрыва: относительно центра Луны ([onMoon]) или поля.
  final Offset offset;

  /// true — взрыв на поверхности Луны, false — вспышка в точке поля.
  final bool onMoon;

  /// Возраст взрыва, секунды (0 — момент удара).
  final double age;

  /// Длительность жизни взрыва, секунды.
  static const double durationSec = 0.5;

  /// Доля жизни взрыва (0..1): используется визуальным слоем
  /// для отрисовки растущего кратера / затухающей вспышки.
  double get progress => (age / durationSec).clamp(0.0, 1.0);
}

/// Контроллер раунда 3: заставка появления Луны, её гравитация
/// и уязвимость спутника (попадание — взрыв, −1 звезда, след удара).
class RoundThreeController extends RoundTwoController {
  RoundThreeController({
    required super.health,
    RoundPacing? pacing,
    super.rng,
  }) : super(pacing: pacing ?? gameRounds.firstWhere((r) => r.roundNumber == 3));

  // ── Состояние раунда 3 ───────────────────────────────────────────

  /// Геометрия орбиты Луны; создаётся в [attachField] (известен aspect).
  MoonOrbit? _orbit;

  /// Прошедшее время стартовой заставки, секунды.
  double introElapsed = 0;

  /// Число попаданий астероидов в Луну за раунд.
  int moonImpacts = 0;

  /// Активные взрывы (кратеры на Луне и вспышки на поле).
  final List<ImpactExplosion> _explosions = <ImpactExplosion>[];

  // ── Геттеры ──────────────────────────────────────────────────────

  /// Геометрия орбиты; доступна после [attachField].
  MoonOrbit get orbit => _orbit!;

  /// Идёт стартовая заставка появления Луны.
  bool get isIntro => introElapsed < pacing.introSec;

  /// Текущая позиция Луны: во время заставки — [MoonOrbit.introPosition],
  /// после — [MoonOrbit.orbitPosition] по таймеру раунда.
  Offset get moonPosition =>
      isIntro ? orbit.introPosition(introElapsed) : orbit.orbitPosition(roundElapsed);

  /// Неизменяемый список активных взрывов.
  List<ImpactExplosion> get explosions =>
      List<ImpactExplosion>.unmodifiable(_explosions);

  // ── Точки расширения раунда 2 ────────────────────────────────────

  @override
  GravityWell? get extraGravity {
    if (_orbit == null || isIntro) return null;
    return GravityWell(
      center: moonPosition,
      mu: MoonOrbit.moonMu,
      minDistance: orbit.moonRadius,
    );
  }

  @override
  bool resolveExtraImpact(AsteroidSim sim) {
    if (_orbit == null) return false;
    final d = sim.position - moonPosition;
    if (d.distance > orbit.moonRadius + sim.asteroidRadius * 0.5) return false;
    final dir = d.distance < 1e-9 ? const Offset(0, -1) : d / d.distance;
    moonImpacts++;
    health.applyMoonImpact(impactKindFor(sim), dir);
    _explosions.add(ImpactExplosion(offset: dir * orbit.moonRadius, onMoon: true));
    if (health.isDestroyed) {
      state = RoundState.defeat;
    }
    return true;
  }

  @override
  void onEarthHit(AsteroidSim sim) {
    _explosions.add(ImpactExplosion(offset: sim.position, onMoon: false));
  }

  // ── Точки расширения для раунда 4 ────────────────────────────────

  /// Ставить ли демонстрационный астероид раунда 3 при старте и рестарте.
  @protected
  bool get hasDemoAsteroid => true;

  // ── Жизненный цикл ───────────────────────────────────────────────

  /// Привязка к размеру поля (вызывается из build экрана).
  ///
  /// Создаёт [MoonOrbit] по aspect и длительности заставки, затем
  /// вызывает [super.attachField] и выставляет демонстрационный астероид
  /// ([_placeDemoAsteroid]). Не уведомляет слушателей: метод вызывается
  /// из build, до первого кадра заставки.
  @override
  void attachField({required double aspect, required double earthRadius}) {
    if (isAttached) return;
    _orbit = MoonOrbit(aspect: aspect, introSec: pacing.introSec.toDouble());
    super.attachField(aspect: aspect, earthRadius: earthRadius);
    _placeDemoAsteroid();
  }

  /// Ставит первый астероид ровно на верхнюю границу поля в правой части,
  /// курсом вниз на [AsteroidSim.targetSpeed], чтобы он встретил Луну
  /// в правой точке орбиты ([MoonOrbit.demoMeetSec]) без срабатывания wrap.
  ///
  /// Выход, если орбита ещё не создана, поле пустое или aspect < 1
  /// (на узких полях правая точка орбиты слишком близка к краю).
  void _placeDemoAsteroid() {
    if (!hasDemoAsteroid) return;
    final moonOrbit = _orbit;
    if (moonOrbit == null || asteroids.isEmpty) return;
    if (moonOrbit.aspect < 1) return;
    final x = moonOrbit.center.dx + 0.54;
    if (x + RoundTwoController.asteroidRadius > moonOrbit.aspect) return;
    final sim = asteroids.first.sim;
    sim.position = Offset(x, -RoundTwoController.asteroidRadius);
    sim.velocity = Offset(0, sim.targetSpeed);
  }

  /// Шаг раунда на [dt] секунд реального времени (гоняется Ticker'ом).
  ///
  /// Во время заставки ([isIntro]) астероиды не движутся и спавн не
  /// работает: время уходит только в [introElapsed]. После заставки
  /// остаток шага передаётся в [super.update], который применяет
  /// [extraGravity] (Луна) и [resolveExtraImpact] (попадание в Луну).
  @override
  void update(double dt) {
    if (!isAttached || dt <= 0) return;

    // Раунд остановлен (победа/поражение): только стареем взрывы.
    if (state != RoundState.playing) {
      _ageExplosions(dt);
      notifyListeners();
      return;
    }

    var rest = dt;
    if (isIntro) {
      final used = math.min(dt, pacing.introSec - introElapsed);
      introElapsed += used;
      rest -= used;
      if (pacing.introSec - introElapsed < 1e-9) {
        introElapsed = pacing.introSec.toDouble();
      }
      if (rest <= 1e-9) {
        notifyListeners();
        return;
      }
    }

    _ageExplosions(rest);
    super.update(rest);
  }

  /// Отбивание во время заставки недоступно: Луна ещё выходит на орбиту,
  /// астероиды не движутся.
  @override
  bool tryDeflect(Offset fieldPosition, Offset direction) {
    if (isIntro) return false;
    return super.tryDeflect(fieldPosition, direction);
  }

  /// Рестарт раунда: заставка, счётчик ударов по Луне и взрывы
  /// сбрасываются, затем пересоздаётся демонстрационный астероид.
  @override
  void reset() {
    introElapsed = 0;
    moonImpacts = 0;
    _explosions.clear();
    super.reset();
    _placeDemoAsteroid();
    notifyListeners();
  }

  // ── Вспомогательное ──────────────────────────────────────────────

  /// Стареет каждый взрыв на [dt] и удаляет завершившие жизнь
  /// ([ImpactExplosion.age] >= [ImpactExplosion.durationSec]).
  void _ageExplosions(double dt) {
    for (var i = _explosions.length - 1; i >= 0; i--) {
      final nextAge = _explosions[i].age + dt;
      if (nextAge >= ImpactExplosion.durationSec) {
        _explosions.removeAt(i);
      } else {
        _explosions[i] = ImpactExplosion(
          offset: _explosions[i].offset,
          onMoon: _explosions[i].onMoon,
          age: nextAge,
        );
      }
    }
  }
}
