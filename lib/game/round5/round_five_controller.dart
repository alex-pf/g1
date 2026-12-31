/// Контроллер раунда 5 «Спасательные капсулы» (US-05, issue #9).
///
/// Поверх [RoundFourController] добавляет механику спасательных капсул:
/// 1) капсулы появляются по расписанию [RoundPacing.capsuleSpawnsSec]
///    и летят к Земле с базовой скоростью, рассчитанной на пролёт
///    за [flightSec] с учётом роста темпа;
/// 2) касание капсулы захватывает её: плавное ведение меняет её
///    траекторию ([CapsuleTouches.steerTargets]), резкий удар
///    ([GiantTouchVerdict.strike]) в зоне [HitboxSpec.strikeZonePt]
///    снимает капсулу с поля без начисления шкалы;
/// 3) второй палец на захваченной капсуле при силовом толчке
///    ([TwoFingerVerdict.powerPush]) тоже снимает её с поля;
/// 4) капсула, долетевшая до Земли, начисляет четверти шкалы
///    ([CapsuleEffectKind.landed]); столкновение с астероидом
///    уничтожает обоих ([CapsuleEffectKind.destroyed]);
/// 5) Луна на капсулу не влияет ([resolveExtraImpact]).
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../health/impact_kind.dart';
import '../hitboxes/hitbox_spec.dart';
import '../pacing/pacing_rules.dart';
import '../pacing/round_pacing.dart';
import '../pacing/rounds.dart';
import '../pacing/threat_type.dart';
import '../round1/asteroid_sim.dart';
import '../round4/giant_touch.dart';
import '../round4/round_four_controller.dart';
import 'capsule_state.dart';

export '../round4/round_four_controller.dart';
export 'capsule_state.dart';

/// Контроллер раунда 5: спасательные капсулы летят к Земле, ведутся
/// касанием, снимаются ударом и начисляют четверти шкалы при посадке.
class RoundFiveController extends RoundFourController {
  RoundFiveController({
    required super.health,
    RoundPacing? pacing,
    super.rng,
  }) : super(pacing: pacing ?? gameRounds.firstWhere((r) => r.roundNumber == 5));

  // ── Константы ────────────────────────────────────────────────────

  /// Время пролёта капсулы до Земли, секунды (база для базовой скорости).
  static const double flightSec = 3.2;

  /// Масштаб pt → единицы поля (унаследован от раунда 4).
  static const double _k = RoundFourController.radiusPerPt;

  /// Спецификация хитбокса капсулы (зона касания, тело, зона удара).
  static final HitboxSpec _spec = hitboxSpecs[ThreatType.escapeCapsule]!;

  // ── Состояние ────────────────────────────────────────────────────

  /// Радиус Земли в единицах поля (запоминается при [attachField]).
  double _earthRadius = 0.25;

  /// Индекс следующего планового появления капсулы в расписании.
  int _nextCapsule = 0;

  /// Активные захваты капсул пальцами.
  final CapsuleTouches _touches = CapsuleTouches();

  /// Эффекты посадок и снятий капсул с поля (для отрисовки).
  final List<CapsuleEffect> _effects = [];

  /// Эффекты капсул (неизменяемый список для экрана).
  List<CapsuleEffect> get capsuleEffects =>
      List<CapsuleEffect>.unmodifiable(_effects);

  // ── Помощники ────────────────────────────────────────────────────

  /// Является ли объект [t] спасательной капсулой.
  bool _isCapsule(TrackedAsteroid t) => t.type == ThreatType.escapeCapsule;

  /// Есть ли среди объектов поля капсула с симуляцией [s].
  bool _isCapsuleSim(AsteroidSim s) {
    for (final t in asteroids) {
      if (_isCapsule(t) && identical(t.sim, s)) return true;
    }
    return false;
  }

  /// Палец покинул зону захвата капсулы [c] (с запасом раунда 4).
  bool _tooFar(CapsuleCapture c) =>
      (c.fieldPosition - c.capsule.sim.position).distance >
      hitRadiusFor(c.capsule) * RoundFourController.captureRadiusFactor;

  // ── Переопределения ──────────────────────────────────────────────

  @override
  bool get hasDemoAsteroid => false;

  @override
  bool get replenishesInitialThreats => false;

  @override
  void attachField({required double aspect, required double earthRadius}) {
    if (!isAttached) _earthRadius = earthRadius;
    super.attachField(aspect: aspect, earthRadius: earthRadius);
  }

  @override
  double bodyRadiusFor(ThreatType type) {
    if (type != ThreatType.escapeCapsule) return super.bodyRadiusFor(type);
    return (_spec.visualMinPt + _spec.visualMaxPt) / 2 * _k;
  }

  @override
  double hitRadiusFor(TrackedAsteroid tracked) {
    if (!_isCapsule(tracked)) return super.hitRadiusFor(tracked);
    return _spec.touchZonePt * _k;
  }

  @override
  double baseSpeedFor(ThreatType type) {
    if (type != ThreatType.escapeCapsule) return super.baseSpeedFor(type);
    final r = bodyRadiusFor(type);
    final d = math.min(orbit.aspect, 1.0) / 2 +
        2 * r -
        _earthRadius -
        0.5 * r;
    return d / (flightSec * pacing.speedGrowth.multiplierAt(roundElapsed));
  }

  @override
  ThreatType nextReinforcementType() {
    final types = pacing.spawnTypes.toList();
    return types[random.nextInt(types.length)];
  }

  @override
  ImpactKind impactKindFor(AsteroidSim sim) {
    if (_isCapsuleSim(sim)) return ImpactKind.capsule;
    return super.impactKindFor(sim);
  }

  @override
  bool isGuided(TrackedAsteroid tracked) =>
      _touches.captureOf(tracked)?.guided ?? false;

  /// Ближайший враждебный объект под пальцем, а при его отсутствии —
  /// ближайшая капсула.
  @override
  TrackedAsteroid? nearestTarget(Offset p) {
    TrackedAsteroid? hostile;
    TrackedAsteroid? capsule;
    var hostileDistance = double.infinity;
    var capsuleDistance = double.infinity;
    for (final t in asteroids) {
      final d = (p - t.sim.position).distance;
      if (d > hitRadiusFor(t)) continue;
      if (t.type.isHostile) {
        if (d < hostileDistance) {
          hostile = t;
          hostileDistance = d;
        }
      } else if (d < capsuleDistance) {
        capsule = t;
        capsuleDistance = d;
      }
    }
    return hostile ?? capsule;
  }

  @override
  bool tryDeflect(Offset p, Offset dir) {
    if (nearestTarget(p)?.type == ThreatType.escapeCapsule) return false;
    return super.tryDeflect(p, dir);
  }

  @override
  bool resolveExtraImpact(AsteroidSim sim) {
    if (_isCapsuleSim(sim)) return health.isDestroyed;
    return super.resolveExtraImpact(sim);
  }

  @override
  void onEarthHit(AsteroidSim sim) {
    if (!_isCapsuleSim(sim)) {
      super.onEarthHit(sim);
      return;
    }
    _effects.add(
      CapsuleEffect(
        kind: CapsuleEffectKind.landed,
        position: sim.position,
        healedQuarters: health.events.last.quartersDelta,
      ),
    );
  }

  @override
  void handleCollision(
      TrackedAsteroid a, TrackedAsteroid b, Set<TrackedAsteroid> removed) {
    if (_isCapsule(a) == _isCapsule(b)) {
      super.handleCollision(a, b, removed);
      return;
    }
    final capsule = _isCapsule(a) ? a : b;
    final other = _isCapsule(a) ? b : a;
    if ((a.sim.position - b.sim.position).distance >=
        a.sim.asteroidRadius + b.sim.asteroidRadius) {
      return;
    }
    removed.add(capsule);
    _effects.add(
      CapsuleEffect(kind: CapsuleEffectKind.destroyed, position: capsule.sim.position),
    );
    if (other.type == ThreatType.asteroid) {
      removed.add(other);
      addFlash(other.sim.position);
    }
  }

  // ── Жизненный цикл касаний ───────────────────────────────────────

  @override
  bool onTouchDown(int pointer, Offset positionPt, double fieldHeightPt,
      Duration timeStamp) {
    if (!isAttached ||
        state != RoundState.playing ||
        isIntro ||
        fieldHeightPt <= 0) {
      return false;
    }
    final field = positionPt / fieldHeightPt;
    final target = nearestTarget(field);
    if (target == null || target.type != ThreatType.escapeCapsule) {
      return super.onTouchDown(pointer, positionPt, fieldHeightPt, timeStamp);
    }
    _touches.pointers.add(pointer);
    final existing = _touches.captureOf(target);
    if (existing == null) {
      _touches.captures[pointer] = CapsuleCapture(
        capsule: target,
        pointPt: positionPt,
        fieldPosition: field,
        timeStamp: timeStamp,
      );
      return true;
    }
    if (existing.isPowerPush(positionPt, timeStamp)) {
      _removeCapsule(target);
    }
    return true;
  }

  @override
  bool onTouchMove(int pointer, Offset positionPt, double fieldHeightPt,
      Duration timeStamp) {
    if (!_touches.pointers.contains(pointer)) {
      return super.onTouchMove(pointer, positionPt, fieldHeightPt, timeStamp);
    }
    _process(pointer, positionPt, fieldHeightPt, timeStamp);
    return true;
  }

  @override
  bool onTouchUp(int pointer, Offset positionPt, double fieldHeightPt,
      Duration timeStamp) {
    if (!_touches.pointers.contains(pointer)) {
      return super.onTouchUp(pointer, positionPt, fieldHeightPt, timeStamp);
    }
    _process(pointer, positionPt, fieldHeightPt, timeStamp);
    _touches.lift(pointer);
    return true;
  }

  @override
  bool onTouchCancel(int pointer) {
    if (!_touches.pointers.contains(pointer)) {
      return super.onTouchCancel(pointer);
    }
    _touches.lift(pointer);
    return true;
  }

  // ── Обработка отсчёта касания ────────────────────────────────────

  void _process(int pointer, Offset positionPt, double h, Duration timeStamp) {
    final capture = _touches.captures[pointer];
    if (capture == null || state != RoundState.playing || h <= 0) return;

    final from = capture.lastPointPt;
    final verdict = capture.tracker.addSample(positionPt, timeStamp);
    capture.lastPointPt = positionPt;
    capture.fieldPosition = positionPt / h;

    if (verdict == GiantTouchVerdict.strike &&
        segmentHitsCircle(
          from / h,
          positionPt / h,
          capture.capsule.sim.position,
          _spec.strikeZonePt! * _k,
        )) {
      _removeCapsule(capture.capsule);
      return;
    }

    if (_tooFar(capture)) {
      _touches.captures.remove(pointer);
      notifyListeners();
      return;
    }

    if (verdict == GiantTouchVerdict.guide) {
      _touches.steerTargets[capture.capsule] = capture.tracker.direction;
      if (!capture.guided) {
        capture.guided = true;
        notifyListeners();
      }
    }
  }

  // ── Снятие капсулы с поля ────────────────────────────────────────

  void _removeCapsule(TrackedAsteroid capsule) {
    if (!replaceTracked(capsule, const [])) return;
    _effects.add(
      CapsuleEffect(
          kind: CapsuleEffectKind.destroyed, position: capsule.sim.position),
    );
    _touches.release(capsule);
    notifyListeners();
  }

  // ── Шаг раунда ───────────────────────────────────────────────────

  @override
  void update(double dt) {
    if (isAttached && dt > 0) {
      // Сначала готовый список: map ленивый, после clear() он был бы пуст.
      final aged = _effects
          .map((e) => e.aged(dt))
          .where((e) => !e.isDone)
          .toList();
      _effects
        ..clear()
        ..addAll(aged);
      if (state == RoundState.playing) {
        _touches.steer(RoundFourController.steerRadPerSec * dt);
      }
    }

    super.update(dt);

    if (state != RoundState.playing) {
      _touches.stopGuiding();
    } else {
      final onField = asteroids;
      _touches.captures.removeWhere(
          (_, c) => !onField.contains(c.capsule) || _tooFar(c));
      _touches.steerTargets.removeWhere((c, _) => !onField.contains(c));
      if (isAttached && dt > 0) _maybeSpawnCapsule();
    }
  }

  // ── Появление капсулы по расписанию ──────────────────────────────

  void _maybeSpawnCapsule() {
    if (_nextCapsule >= pacing.capsuleSpawnsSec.length) return;
    if (roundElapsed < pacing.capsuleSpawnsSec[_nextCapsule]) return;
    if (!canSpawnThreat(pacing,
        elapsedSec: roundElapsed,
        activeObjects: asteroids.length,
        incomingType: ThreatType.escapeCapsule)) {
      return;
    }
    final sim = createSim(ThreatType.escapeCapsule)..spawn();
    for (final t in asteroids) {
      if ((sim.position - t.sim.position).distance <
          sim.asteroidRadius + t.sim.asteroidRadius) {
        return;
      }
    }
    addTracked(TrackedAsteroid(sim, type: ThreatType.escapeCapsule));
    _nextCapsule++;
    notifyListeners();
  }

  // ── Рестарт ──────────────────────────────────────────────────────

  @override
  void reset() {
    _touches.clear();
    _effects.clear();
    _nextCapsule = 0;
    super.reset();
  }
}
