/// Контроллер раунда 4 «Хрупкие гиганты» (US-04, issue #8).
///
/// Поверх [RoundThreeController] добавляет механику хрупких гигантов:
/// 1) резкий удар по гиганту (от 900 pt/с, [GiantTouchConfig.strikeSpeedPtPerSec])
///    раскалывает его на 3–4 мелких осколка ([_split]), которые продолжают
///    летать по полю; лимит 6 объектов раскол не отменяет;
/// 2) плавное ведение гиганта (медленнее порога удара) меняет траекторию
///    без разрушения — объект поворачивается к направлению пальца
///    ([_steerTargets], [AsteroidSim.steerTowards]);
/// 3) попадание одного мелкого осколка в Землю или Луну снимает ровно
///    1/4 звезды ([ImpactKind.fragment]) — первые признаки высыхания.
///
/// Правила раунда (кратко): удар от 900 pt/с раскалывает гиганта на 3–4
/// осколка; медленнее — ведение (поворот без разрушения); осколок снимает
/// 1/4 звезды. Хитбоксы — из [hitboxSpecs] (issue #18): зона касания
/// гиганта 98 pt, осколка 58 pt; радиус тела — средний визуальный диаметр
/// (82/26 pt), масштабированный через [radiusPerPt].
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../health/impact_kind.dart';
import '../hitboxes/hitbox_spec.dart';
import '../hitboxes/touch_gesture.dart';
import '../pacing/round_pacing.dart';
import '../pacing/rounds.dart';
import '../pacing/threat_type.dart';
import '../round1/asteroid_sim.dart';
import '../round3/round_three_controller.dart';
import 'giant_touch.dart';

export '../round3/round_three_controller.dart';

/// Захват хрупкого гиганта одним пальцем: трекер жеста, текущая точка
/// поля и флаг наведения (ведение уже началось).
class _GiantCapture {
  _GiantCapture({required this.giant, required this.tracker, required this.fieldPosition});

  /// Гигант, которого ведёт этот палец.
  final TrackedAsteroid giant;

  /// Распознаватель жеста по гиганту (точка нажатия + история отсчётов).
  final GiantTouchTracker tracker;

  /// Последняя известная позиция пальца в единицах поля.
  Offset fieldPosition;

  /// true — по гиганту уже идёт плавное ведение (отсчёт [deflections]).
  bool guided = false;
}

/// Контроллер раунда 4: хрупкие гиганты раскалываются резким ударом
/// (от 900 pt/с) на 3–4 осколка, плавно ведутся касанием, а осколок
/// снимает 1/4 звезды при попадании в Землю или Луну.
class RoundFourController extends RoundThreeController {
  RoundFourController({
    required super.health,
    RoundPacing? pacing,
    super.rng,
  }) : super(pacing: pacing ?? gameRounds.firstWhere((r) => r.roundNumber == 4));

  // ── Константы ────────────────────────────────────────────────────

  /// Множитель скорости осколка относительно базовой скорости астероида.
  static const double fragmentSpeedFactor = 1.35;

  /// Радиус захвата относительно зоны отбивания ([hitRadiusFor]): выход
  /// пальца за эту границу прекращает ведение.
  static const double captureRadiusFactor = 1.5;

  /// Скорость поворота гиганта к направлению пальца, рад/с.
  static const double steerRadPerSec = 2 * math.pi;

  /// Разброс угла разлёта осколков вокруг равномерного разбиения, рад.
  static const double splitJitterRad = 15 * math.pi / 180;

  /// Масштаб: 45 pt диаметра = радиус 0.045 (единицы поля).
  /// Используется и раундом 5 для капсулы.
  static const double radiusPerPt = RoundTwoController.asteroidRadius / 45;

  // ── Состояние ────────────────────────────────────────────────────

  /// Активные захваты гигантов по pointer id.
  final Map<int, _GiantCapture> _captures = {};

  /// Пальцы, начавшие жест на гиганте: до отрыва они не действуют на
  /// другие объекты, даже если захват прекращён.
  final Set<int> _ownedPointers = {};

  /// Целевые направления ведения гигантов (завершаются после отпускания).
  final Map<TrackedAsteroid, Offset> _steerTargets = {};

  // ── Переопределения ──────────────────────────────────────────────

  @override
  bool get hasDemoAsteroid => false;

  @override
  bool get replenishesInitialThreats => false;

  @override
  double bodyRadiusFor(ThreatType type) {
    final spec = hitboxSpecs[type];
    if (spec == null) return super.bodyRadiusFor(type);
    switch (type) {
      case ThreatType.giant:
      case ThreatType.giantFragment:
        return (spec.visualMinPt + spec.visualMaxPt) / 2 * radiusPerPt;
      default:
        return super.bodyRadiusFor(type);
    }
  }

  @override
  double baseSpeedFor(ThreatType type) {
    if (type == ThreatType.giantFragment) {
      return RoundTwoController.baseSpeed * fragmentSpeedFactor;
    }
    return super.baseSpeedFor(type);
  }

  @override
  double hitRadiusFor(TrackedAsteroid tracked) {
    switch (tracked.type) {
      case ThreatType.giant:
      case ThreatType.giantFragment:
        return hitboxSpecs[tracked.type]!.touchZonePt * radiusPerPt;
      default:
        return super.hitRadiusFor(tracked);
    }
  }

  @override
  ImpactKind impactKindFor(AsteroidSim sim) {
    for (final tracked in asteroids) {
      if (identical(tracked.sim, sim)) {
        switch (tracked.type) {
          case ThreatType.giant:
            return ImpactKind.giant;
          case ThreatType.giantFragment:
            return ImpactKind.fragment;
          default:
            return ImpactKind.asteroid;
        }
      }
    }
    return ImpactKind.asteroid;
  }

  @override
  bool isGuided(TrackedAsteroid tracked) {
    for (final capture in _captures.values) {
      if (capture.giant == tracked && capture.guided) return true;
    }
    return false;
  }

  @override
  bool tryDeflect(Offset fieldPosition, Offset direction) {
    if (nearestTarget(fieldPosition)?.type == ThreatType.giant) {
      return false;
    }
    return super.tryDeflect(fieldPosition, direction);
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
    if (target == null || target.type != ThreatType.giant) return false;

    _ownedPointers.add(pointer);

    _GiantCapture? existing;
    for (final capture in _captures.values) {
      if (identical(capture.giant, target)) {
        existing = capture;
        break;
      }
    }
    if (existing == null) {
      _captures[pointer] = _GiantCapture(
        giant: target,
        tracker: GiantTouchTracker(
          position: positionPt,
          timeStamp: timeStamp,
        ),
        fieldPosition: field,
      );
      return true;
    }

    // Второй палец на уже захваченном гиганте: классификация жеста.
    final first = TouchContact(
      id: 0,
      xPt: existing.tracker.downPosition.dx,
      yPt: existing.tracker.downPosition.dy,
      downAtMs: existing.tracker.downTime.inMilliseconds,
    );
    final second = TouchContact(
      id: 1,
      xPt: positionPt.dx,
      yPt: positionPt.dy,
      downAtMs: timeStamp.inMilliseconds,
    );
    final verdict =
        const TwoFingerGestureClassifier().classify(first, second);
    if (verdict == TwoFingerVerdict.powerPush) {
      final mid = (existing.tracker.downPosition + positionPt) /
          (2 * fieldHeightPt);
      final toCenter = target.sim.position - mid;
      final direction =
          toCenter.distance < 1e-6 ? target.sim.velocity : toCenter;
      _split(target, direction);
    }
    return true;
  }

  @override
  bool onTouchMove(int pointer, Offset positionPt, double fieldHeightPt,
      Duration timeStamp) {
    if (!_ownedPointers.contains(pointer)) return false;
    _processSample(pointer, positionPt, fieldHeightPt, timeStamp);
    return true;
  }

  @override
  bool onTouchUp(int pointer, Offset positionPt, double fieldHeightPt,
      Duration timeStamp) {
    if (!_ownedPointers.contains(pointer)) return false;
    _processSample(pointer, positionPt, fieldHeightPt, timeStamp);
    _captures.remove(pointer);
    _ownedPointers.remove(pointer);
    return true;
  }

  @override
  bool onTouchCancel(int pointer) {
    if (!_ownedPointers.contains(pointer)) return false;
    _captures.remove(pointer);
    _ownedPointers.remove(pointer);
    return true;
  }

  // ── Обработка отсчёта касания ────────────────────────────────────

  void _processSample(int pointer, Offset positionPt, double fieldHeightPt,
      Duration timeStamp) {
    final capture = _captures[pointer];
    if (capture == null ||
        state != RoundState.playing ||
        fieldHeightPt <= 0) {
      return;
    }

    final verdict = capture.tracker.addSample(positionPt, timeStamp);

    // Удар проверяется строго до проверки расстояния.
    if (verdict == GiantTouchVerdict.strike) {
      _split(capture.giant, capture.tracker.direction);
      return;
    }

    capture.fieldPosition = positionPt / fieldHeightPt;
    if (_isTooFar(capture)) {
      _captures.remove(pointer);
      notifyListeners();
      return;
    }

    if (verdict == GiantTouchVerdict.guide) {
      _steerTargets[capture.giant] = capture.tracker.direction;
      if (!capture.guided) {
        capture.guided = true;
        deflections++;
        notifyListeners();
      }
    }
  }

  bool _isTooFar(_GiantCapture c) =>
      (c.fieldPosition - c.giant.sim.position).distance >
      hitRadiusFor(c.giant) * captureRadiusFactor;

  // ── Раскол гиганта ───────────────────────────────────────────────

  void _split(TrackedAsteroid giant, Offset direction) {
    final count = 3 + random.nextInt(2);
    final base = direction.direction;
    final center = giant.sim.position;

    final fragments = <TrackedAsteroid>[];
    for (var i = 0; i < count; i++) {
      final angle =
          base + 2 * math.pi * i / count + (random.nextDouble() * 2 - 1) * splitJitterRad;
      final unit = Offset(math.cos(angle), math.sin(angle));
      final sim = createSim(ThreatType.giantFragment);
      sim.position = center + unit * (giant.sim.asteroidRadius * 0.5);
      sim.velocity = unit * sim.targetSpeed;
      fragments.add(TrackedAsteroid(sim, type: ThreatType.giantFragment));
    }

    if (!replaceTracked(giant, fragments)) return;

    _steerTargets.remove(giant);
    _captures.removeWhere((_, c) => c.giant == giant);
    addFlash(center);
    notifyListeners();
  }

  // ── Шаг раунда ───────────────────────────────────────────────────

  @override
  void update(double dt) {
    if (isAttached && state == RoundState.playing && dt > 0) {
      for (final giant in _steerTargets.keys.toList()) {
        final done = giant.sim.steerTowards(
          _steerTargets[giant]!,
          steerRadPerSec * dt,
        );
        if (done && !_captures.values.any((c) => c.giant == giant)) {
          _steerTargets.remove(giant);
        }
      }
    }

    super.update(dt);

    if (state != RoundState.playing) {
      _captures.clear();
      _steerTargets.clear();
    } else {
      final onField = asteroids;
      _captures.removeWhere((_, c) => !onField.contains(c.giant) || _isTooFar(c));
      _steerTargets.removeWhere((giant, _) => !onField.contains(giant));
    }
  }

  // ── Рестарт ──────────────────────────────────────────────────────

  @override
  void reset() {
    _captures.clear();
    _ownedPointers.clear();
    _steerTargets.clear();
    super.reset();
  }
}
