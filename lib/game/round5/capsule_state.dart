/// Вспомогательные модели капсулы раунда 5 (US-05, issue #9), без UI.
library;

import 'dart:ui' show Offset;

import '../hitboxes/touch_gesture.dart';
import '../round2/round_two_controller.dart';
import '../round4/giant_touch.dart';

/// Вид эффекта: посадка на Землю или снятие с поля в космосе.
enum CapsuleEffectKind { landed, destroyed }

/// Эффект капсулы: посадка на Землю или снятие с поля в космосе.
///
/// Хранит вид эффекта, позицию в единицах поля, возраст в секундах
/// и фактически начисленные четверти шкалы (0 при полной шкале).
class CapsuleEffect {
  const CapsuleEffect({
    required this.kind,
    required this.position,
    this.age = 0,
    this.healedQuarters = 0,
  });

  final CapsuleEffectKind kind;
  final Offset position; // единицы поля
  final double age; // секунды
  final int healedQuarters; // фактически начислено, 0 при полной шкале

  /// Длительность эффекта посадки, секунды.
  static const double landedDurationSec = 0.8;

  /// Длительность эффекта снятия с поля, секунды.
  static const double destroyedDurationSec = 0.5;

  /// Длительность эффекта по его виду.
  double get durationSec => kind == CapsuleEffectKind.landed
      ? landedDurationSec
      : destroyedDurationSec;

  /// Доля прошедшего времени от длительности, от 0 до 1.
  double get progress => (age / durationSec).clamp(0.0, 1.0);

  /// Эффект завершился: возраст не меньше длительности.
  bool get isDone => age >= durationSec;

  /// Тот же эффект с возрастом, увеличенным на [dt] секунд.
  CapsuleEffect aged(double dt) => CapsuleEffect(
        kind: kind,
        position: position,
        age: age + dt,
        healedQuarters: healedQuarters,
      );
}

/// Захват капсулы одним пальцем.
///
/// Хранит захваченную капсулу, трекер жеста (как у хрупкого гиганта),
/// последнюю точку пальца в pt и её же в единицах поля, а также признак
/// ведения капсулы.
class CapsuleCapture {
  CapsuleCapture({
    required this.capsule,
    required Offset pointPt,
    required this.fieldPosition,
    required Duration timeStamp,
  })  : lastPointPt = pointPt,
        tracker = GiantTouchTracker(position: pointPt, timeStamp: timeStamp);

  final TrackedAsteroid capsule;
  final GiantTouchTracker tracker;
  Offset lastPointPt; // последняя точка пальца, pt
  Offset fieldPosition; // она же в единицах поля
  bool guided = false;

  /// Второй палец в точке [pointPt] образует жест двумя пальцами.
  ///
  /// Жест считается силовым толчком, если классификатор двух пальцев
  /// возвращает [TwoFingerVerdict.powerPush].
  bool isPowerPush(Offset pointPt, Duration timeStamp) {
    final first = TouchContact(
      id: 0,
      xPt: tracker.downPosition.dx,
      yPt: tracker.downPosition.dy,
      downAtMs: tracker.downTime.inMilliseconds,
    );
    final second = TouchContact(
      id: 1,
      xPt: pointPt.dx,
      yPt: pointPt.dy,
      downAtMs: timeStamp.inMilliseconds,
    );
    return const TwoFingerGestureClassifier().classify(first, second) ==
        TwoFingerVerdict.powerPush;
  }
}

/// Захваты капсул, их пальцы и целевые направления ведения.
///
/// По пальцу ищется захват капсулы; по капсуле — куда её вести.
/// При отрыве пальца или покидании поля записи убираются.
class CapsuleTouches {
  final Map<int, CapsuleCapture> captures = {};
  final Set<int> pointers = {}; // пальцы, начавшие жест на капсуле
  final Map<TrackedAsteroid, Offset> steerTargets = {};

  /// Захват, удерживающий капсулу [capsule], или null.
  CapsuleCapture? captureOf(TrackedAsteroid capsule) {
    for (final c in captures.values) {
      if (identical(c.capsule, capsule)) return c;
    }
    return null;
  }

  /// Палец оторван от экрана: убираем захват и сам палец.
  void lift(int pointer) {
    captures.remove(pointer);
    pointers.remove(pointer);
  }

  /// Капсула покинула поле: убираем её захваты и цель ведения.
  void release(TrackedAsteroid capsule) {
    captures.removeWhere((_, c) => identical(c.capsule, capsule));
    steerTargets.remove(capsule);
  }

  /// Поворачивает ведомые капсулы не более чем на [maxRadians].
  ///
  /// Капсула, дошедшая до цели и больше не удерживаемая пальцем,
  /// убирается из целей ведения.
  void steer(double maxRadians) {
    for (final capsule in steerTargets.keys.toList()) {
      final done = capsule.sim.steerTowards(steerTargets[capsule]!, maxRadians);
      if (done && captureOf(capsule) == null) steerTargets.remove(capsule);
    }
  }

  /// Прекращает ведение: сбрасывает захваты и цели.
  void stopGuiding() {
    captures.clear();
    steerTargets.clear();
  }

  /// Полная очистка: ведение и пальцы.
  void clear() {
    stopGuiding();
    pointers.clear();
  }
}

/// Пересекает ли отрезок [a]–[b] круг (граница включительно).
///
/// При вырожденном отрезке (длина почти ноль) проверяется расстояние
/// от точки [a] до центра; иначе — расстояние от центра до ближайшей
/// точки отрезка, найденной проекцией на него.
bool segmentHitsCircle(Offset a, Offset b, Offset center, double radius) {
  final ab = b - a;
  final len2 = ab.distanceSquared;
  if (len2 < 1e-12) return (a - center).distance <= radius;
  final ac = center - a;
  final t = ((ac.dx * ab.dx + ac.dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (a + ab * t - center).distance <= radius;
}
