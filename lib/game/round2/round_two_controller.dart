/// Контроллер раунда 2 «Множественные угрозы» (US-02, issue #5).
///
/// Связывает физику нескольких астероидов ([AsteroidSim]) со шкалой
/// жизней ([PlanetHealth]): 2–4 объекта на поле по конфигурации
/// [RoundPacing] (issue #16), мультитач-отбивание независимых целей,
/// столкновения астероидов в воздухе ([resolveAsteroidCollision]),
/// плавный рост скорости всех объектов по таймеру раунда, попадание —
/// −1 звезда с привязкой к точке удара (локальный кратер, #15).
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import '../health/impact_kind.dart';
import '../health/planet_health.dart';
import '../pacing/round_pacing.dart';
import '../pacing/rounds.dart';
import '../pacing/threat_type.dart';
import '../round1/asteroid_sim.dart';
import '../round1/round_one_controller.dart' show HitFlash, RoundState;
import 'asteroid_collisions.dart';

export '../round1/round_one_controller.dart' show RoundState;

/// Отслеживаемый объект раунда 2: симуляция полёта, тип угрозы и его след
/// траектории (единицы поля); `null` в следе — разрыв линии
/// (переход через край поля), чтобы след не «прочёсывал» экран.
class TrackedAsteroid {
  TrackedAsteroid(this.sim, {this.type = ThreatType.asteroid});

  /// Симуляция полёта объекта.
  final AsteroidSim sim;

  /// Тип угрозы, который представляет этот объект.
  final ThreatType type;

  /// След траектории этого астероида.
  final List<Offset?> trail = <Offset?>[];
}

/// Контроллер раунда 2: 2–4 астероида, столкновения, мультитач,
/// общий рост скорости по таймеру раунда.
class RoundTwoController extends ChangeNotifier {
  RoundTwoController({
    required this.health,
    RoundPacing? pacing,
    math.Random? rng,
  })  : pacing = pacing ??
            gameRounds.firstWhere((round) => round.roundNumber == 2),
        _rng = rng ?? math.Random();

  /// Шкала жизней Земли (общая с индикатором и визуалом планеты).
  final PlanetHealth health;

  /// Конфигурация темпа раунда (issue #16, раунд 2).
  final RoundPacing pacing;

  final math.Random _rng;

  /// Радиус астероида в единицах поля (как в раунде 1).
  static const double asteroidRadius = 0.045;

  /// Базовая скорость (множитель темпа 1.0), единиц поля в секунду.
  static const double baseSpeed = 0.24;

  /// Радиус зоны отбивания в радиусах астероида (щедрая зона для детских
  /// пальцев; точные хитбоксы — #18).
  static const double hitRadiusFactor = 2.0;

  /// Минимальная зона отбивания в единицах поля (~60 pt на планшете).
  static const double minHitRadius = 0.08;

  /// Длительность вспышки отбивания, секунды.
  static const double flashDurationSec = 0.25;

  final List<TrackedAsteroid> _asteroids = <TrackedAsteroid>[];
  final List<({Offset position, double age})> _flashes =
      <({Offset position, double age})>[];
  bool _disposed = false;

  double _aspect = 1.6;
  double _earthRadius = 0.25;
  bool _attached = false;

  /// Момент следующего планового подкрепления, секунды от старта раунда.
  double _nextSpawnAtSec = 0;

  /// Состояние раунда.
  RoundState state = RoundState.playing;

  /// Прошедшее реальное время раунда, секунды.
  double roundElapsed = 0;

  /// Число успешных отбиваний за раунд.
  int deflections = 0;

  /// Число попаданий в Землю за раунд.
  int impacts = 0;

  /// Число столкновений астероидов между собой за раунд.
  int collisions = 0;

  /// Астероиды на поле (2–4 по ходу раунда).
  List<TrackedAsteroid> get asteroids =>
      List<TrackedAsteroid>.unmodifiable(_asteroids);

  /// Симуляция доступна после [attachField].
  bool get isAttached => _attached;

  /// Остаток таймера раунда, секунды.
  double get remainingSec =>
      math.max(0, pacing.durationSec - roundElapsed).toDouble();

  /// Доля истёкшего времени раунда (0..1) для индикатора.
  double get elapsedFraction =>
      (roundElapsed / pacing.durationSec).clamp(0.0, 1.0);

  /// Зона отбивания в единицах поля.
  double get hitRadius =>
      math.max(asteroidRadius * hitRadiusFactor, minHitRadius);

  /// Активные вспышки отбивания.
  List<HitFlash> get flashes => List<HitFlash>.unmodifiable(
        _flashes.map(
          (f) => HitFlash(
            position: f.position,
            progress: (f.age / flashDurationSec).clamp(0.0, 1.0),
          ),
        ),
      );

  // ── Точки расширения для раунда 3 ────────────────────────────────

  /// Дополнительный центр притяжения (например, Луна на орбите Земли).
  ///
  /// Раунд 2 не использует гравитационную яму: по умолчанию `null`,
  /// поэтому [AsteroidSim.update] вызывается без `extraGravity` и
  /// поведение раунда 2 не меняется. Раунд 3 переопределяет геттер,
  /// возвращая [GravityWell] спутника.
  @protected
  GravityWell? get extraGravity => null;

  /// Разрешение дополнительного попадания (например, в Луну).
  ///
  /// Возвращает `true`, если астероид [sim] должен быть снят с поля
  /// как «попавший в спутник»: контроллер удаляет его из списка без
  /// списания звезды Земли. Раунд 2 не имеет спутника — всегда
  /// возвращает `false`. Раунд 3 переопределяет метод, фиксируя
  /// взрыв, списание звезды из общего пула и след удара на поверхности.
  @protected
  bool resolveExtraImpact(AsteroidSim sim) => false;

  /// Обработка попадания в Землю после применения урона.
  ///
  /// Вызывается в [_onEarthImpact] после [health.applyImpact] и до
  /// проверки [health.isDestroyed]. Раунд 2 не делает ничего;
  /// раунд 3 использует хук для реакции на удар по планете
  /// (например, для обновления визуала или статистики).
  @protected
  void onEarthHit(AsteroidSim sim) {}

  // ── Точки расширения для раунда 4 ────────────────────────────────

  /// Генератор случайных чисел раунда (порядок обращений не меняется).
  @protected
  math.Random get random => _rng;

  /// Радиус тела для типа угрозы [type] (по умолчанию — радиус астероида).
  @protected
  double bodyRadiusFor(ThreatType type) => asteroidRadius;

  /// Базовая скорость для типа угрозы [type] (по умолчанию — базовая скорость).
  @protected
  double baseSpeedFor(ThreatType type) => baseSpeed;

  /// Восполняет ли раунд стартовый состав объектов немедленно.
  @protected
  bool get replenishesInitialThreats => true;

  /// Вид урона при попадании объекта [sim] в Землю.
  @protected
  ImpactKind impactKindFor(AsteroidSim sim) => ImpactKind.asteroid;

  /// Зона отбивания отслеживаемого объекта [tracked] в единицах поля.
  double hitRadiusFor(TrackedAsteroid tracked) => hitRadius;

  /// Управляется ли объект [tracked] (например, зонд после отбивания).
  ///
  /// Нужен отрисовке: по умолчанию ни один объект не управляется.
  bool isGuided(TrackedAsteroid tracked) => false;

  /// Создаёт [AsteroidSim] для типа угрозы [type] без вызова [AsteroidSim.spawn].
  ///
  /// Часы объекта синхронизируются с таймером раунда ([roundElapsed]).
  @protected
  AsteroidSim createSim(ThreatType type) {
    final sim = AsteroidSim(
      fieldAspect: _aspect,
      earthRadius: _earthRadius,
      asteroidRadius: bodyRadiusFor(type),
      baseSpeed: baseSpeedFor(type),
      growth: pacing.speedGrowth,
      rng: _rng,
    );
    sim.elapsed = roundElapsed;
    return sim;
  }

  /// Заменяет [target] на [replacements] в списке объектов.
  ///
  /// Возвращает `false`, если [target] не найден в [_asteroids];
  /// иначе удаляет его и добавляет [replacements] в конец списка.
  /// Слушатели не уведомляются.
  @protected
  bool replaceTracked(
      TrackedAsteroid target, List<TrackedAsteroid> replacements) {
    final index = _asteroids.indexOf(target);
    if (index < 0) return false;
    _asteroids.removeAt(index);
    _asteroids.addAll(replacements);
    return true;
  }

  /// Добавляет вспышку отбивания в точке [position].
  @protected
  void addFlash(Offset position) {
    _flashes.add((position: position, age: 0));
  }

  // ── Точки расширения для раунда 5 ────────────────────────────────

  /// Обработка пары объектов. Объекты из [removed] снимаются с поля
  /// после обхода всех пар.
  @protected
  void handleCollision(TrackedAsteroid a, TrackedAsteroid b,
      Set<TrackedAsteroid> removed) {
    if (resolveAsteroidCollision(a.sim, b.sim)) collisions++;
  }

  /// Добавляет готовый объект на поле; слушатели не уведомляются.
  @protected
  void addTracked(TrackedAsteroid tracked) => _asteroids.add(tracked);

  /// Тип очередного планового подкрепления.
  @protected
  ThreatType nextReinforcementType() => pacing.spawnTypes.first;

  /// Обработчик касания: нажатие пальца.
  ///
  /// [positionPt] — точка в логических px относительно поля,
  /// [timeStamp] — [PointerEvent.timeStamp]. Возвращает `true`, если
  /// экран не должен выполнять стандартную обработку.
  bool onTouchDown(int pointer, Offset positionPt, double fieldHeightPt,
          Duration timeStamp) =>
      false;

  /// Обработчик касания: движение пальца.
  ///
  /// [positionPt] — точка в логических px относительно поля,
  /// [timeStamp] — [PointerEvent.timeStamp]. Возвращает `true`, если
  /// экран не должен выполнять стандартную обработку.
  bool onTouchMove(int pointer, Offset positionPt, double fieldHeightPt,
          Duration timeStamp) =>
      false;

  /// Обработчик касания: отпускание пальца.
  ///
  /// [positionPt] — точка в логических px относительно поля,
  /// [timeStamp] — [PointerEvent.timeStamp]. Возвращает `true`, если
  /// экран не должен выполнять стандартную обработку.
  bool onTouchUp(int pointer, Offset positionPt, double fieldHeightPt,
          Duration timeStamp) =>
      false;

  /// Обработчик касания: отмена касания.
  ///
  /// Возвращает `true`, если экран не должен выполнять стандартную обработку.
  bool onTouchCancel(int pointer) => false;

  // ──────────────────────────────────────────────────────────────────

  /// Привязка к размеру поля (вызывается из layout экрана).
  ///
  /// Идемпотентно: повторные вызовы (поворот экрана) не пересоздают
  /// симуляцию посреди раунда.
  void attachField({
    required double aspect,
    required double earthRadius,
  }) {
    if (_attached) return;
    _attached = true;
    _aspect = aspect;
    _earthRadius = earthRadius;
    _spawnInitial();
  }

  /// Стартовый состав раунда по конфигурации (раунд 2: 2 астероида).
  void _spawnInitial() {
    for (final entry in pacing.initialThreats.entries) {
      for (var i = 0; i < entry.value; i++) {
        _spawnThreat(entry.key);
      }
    }
    _nextSpawnAtSec = pacing.spawnIntervalSec?.toDouble() ??
        double.infinity;
  }

  /// Новая угроза за случайным краем поля. Часы объекта сразу
  /// синхронизируются с таймером раунда: скорость всех объектов
  /// растёт по таймеру раунда, а не по времени жизни объекта (US-02).
  void _spawnThreat(ThreatType type) {
    final sim = createSim(type);
    sim.spawn();
    _asteroids.add(TrackedAsteroid(sim, type: type));
  }

  /// Шаг раунда на [dt] секунд реального времени (гоняется Ticker'ом).
  void update(double dt) {
    if (state != RoundState.playing || !_attached || dt <= 0) return;
    roundElapsed += dt;
    if (roundElapsed >= pacing.durationSec) {
      roundElapsed = pacing.durationSec.toDouble();
      state = RoundState.victory;
      _notify();
      return;
    }

    _maybeSpawn();

    // Один раз за шаг читаем дополнительную гравитацию (раунд 3 — Луна).
    final gravity = extraGravity;

    // Шаг каждого астероида: общие часы темпа — скорость всех объектов
    // растёт по таймеру раунда (US-02, «скорость плавно увеличивается»).
    for (final tracked in _asteroids) {
      final sim = tracked.sim;
      sim.elapsed = roundElapsed;
      final step = sim.update(dt, extraGravity: gravity);
      if (step.wrapped) tracked.trail.add(null);
      tracked.trail.add(sim.position);
      if (tracked.trail.length > 60) {
        tracked.trail.removeRange(0, tracked.trail.length - 60);
      }
    }

    // Столкновения астероидов между собой (US-02, критерий 2).
    final removed = <TrackedAsteroid>{};
    for (var i = 0; i < _asteroids.length; i++) {
      for (var j = i + 1; j < _asteroids.length; j++) {
        final a = _asteroids[i];
        final b = _asteroids[j];
        if (removed.contains(a)) break;
        if (removed.contains(b)) continue;
        handleCollision(a, b, removed);
      }
    }
    if (removed.isNotEmpty) _asteroids.removeWhere(removed.contains);

    // Попадания в Землю: −1 звезда с привязкой к точке удара (кратер).
    for (var i = _asteroids.length - 1; i >= 0; i--) {
      final sim = _asteroids[i].sim;
      if (resolveExtraImpact(sim)) {
        _asteroids.removeAt(i);
        continue;
      }
      if (sim.distanceToEarth <= sim.earthRadius + sim.asteroidRadius * 0.5) {
        _onEarthImpact(sim);
        _asteroids.removeAt(i);
      }
    }

    // Вспышки стареют.
    for (var i = _flashes.length - 1; i >= 0; i--) {
      final age = _flashes[i].age + dt;
      if (age >= flashDurationSec) {
        _flashes.removeAt(i);
      } else {
        _flashes[i] = (position: _flashes[i].position, age: age);
      }
    }

    _notify();
  }

  /// Спавн по конфигурации раунда 2 (#16): подкрепление каждые
  /// `spawnIntervalSec` до лимита `maxObjectsOnScreen`; если после
  /// попадания на поле меньше стартового состава — слот восполняется
  /// сразу; при достижении лимита спавн откладывается до освобождения
  /// слота. За `stopSpawnBeforeEndSec` до конца — стоп-спавн.
  void _maybeSpawn() {
    final interval = pacing.spawnIntervalSec;
    if (interval == null) return;
    if (roundElapsed >= pacing.stopSpawnAtSec) return;
    if (replenishesInitialThreats &&
        _asteroids.length < pacing.initialObjectCount) {
      _spawnThreat(ThreatType.asteroid);
      return;
    }
    if (_asteroids.length < pacing.maxObjectsOnScreen &&
        roundElapsed >= _nextSpawnAtSec) {
      _spawnThreat(nextReinforcementType());
      _nextSpawnAtSec = roundElapsed + interval;
    }
  }

  /// Ближайший к точке касания астероид в его зоне отбивания.
  ///
  /// Мультитач (US-02, критерий 1): каждый палец ищет свою ближайшую
  /// цель, поэтому пальцы обеих рук отбивают разные астероиды
  /// независимо друг от друга.
  TrackedAsteroid? nearestTarget(Offset fieldPosition) {
    TrackedAsteroid? best;
    var bestDistance = double.infinity;
    for (final tracked in _asteroids) {
      final distance = (fieldPosition - tracked.sim.position).distance;
      if (distance <= hitRadiusFor(tracked) && distance < bestDistance) {
        best = tracked;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Отбивание по касанию/свайпу ближайшего к [fieldPosition] астероида.
  ///
  /// [direction] — направление движения пальца (для касания без свайпа —
  /// от пальца через центр астероида). Возвращает true, если астероид
  /// отбит.
  bool tryDeflect(Offset fieldPosition, Offset direction) {
    if (state != RoundState.playing || !_attached) return false;
    final target = nearestTarget(fieldPosition);
    if (target == null) return false;
    if (!target.sim.deflect(direction)) return false;
    deflections++;
    addFlash(target.sim.position);
    _notify();
    return true;
  }

  /// Рестарт раунда: шкала жизней, состав поля и таймер сбрасываются.
  void reset() {
    health.reset();
    state = RoundState.playing;
    roundElapsed = 0;
    deflections = 0;
    impacts = 0;
    collisions = 0;
    _asteroids.clear();
    _flashes.clear();
    if (_attached) _spawnInitial();
    _notify();
  }

  void _onEarthImpact(AsteroidSim sim) {
    final kind = impactKindFor(sim);
    if (kind.isDamage) impacts++;
    health.applyImpact(kind, sim.impactPointOnDisc);
    onEarthHit(sim);
    if (health.isDestroyed) {
      state = RoundState.defeat;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
