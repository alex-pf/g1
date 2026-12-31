import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter_test/flutter_test.dart';

import 'package:g1/game/health/impact_kind.dart';
import 'package:g1/game/health/planet_health.dart';
import 'package:g1/game/pacing/round_pacing.dart';
import 'package:g1/game/pacing/threat_type.dart';
import 'package:g1/game/round5/round_five_controller.dart';

const double _kFieldH = 1000;
const Offset _earthC = Offset(0.8, 0.5);
const Offset _p = Offset(0.3, 0.25);

class _Harness extends RoundFiveController {
  _Harness({required super.health, super.pacing, super.rng});

  TrackedAsteroid put(ThreatType type, Offset position,
      [Offset dir = const Offset(1, 0)]) {
    final sim = createSim(type);
    sim.position = position;
    sim.velocity = dir / dir.distance * sim.targetSpeed;
    final t = TrackedAsteroid(sim, type: type);
    addTracked(t);
    return t;
  }
}

_Harness make({
  int quarters = 14,
  List<int> capsules = const [],
  int seed = 1,
  double aspect = 1.6,
  double earthRadius = 0.25,
}) {
  final h = _Harness(
    health: PlanetHealth(initialQuarters: quarters),
    rng: math.Random(seed),
    pacing: RoundPacing(
      roundNumber: 5,
      name: 'Тест',
      durationSec: 65,
      initialThreats: const {},
      maxObjectsOnScreen: 6,
      speedGrowth:
          const LinearSpeedGrowth(toPercent: 40, durationSec: 65),
      capsuleSpawnsSec: capsules,
    ),
  );
  h.attachField(aspect: aspect, earthRadius: earthRadius);
  return h;
}

Duration ms(int v) => Duration(milliseconds: v);
List<TrackedAsteroid> caps(_Harness c) =>
    c.asteroids.where((t) => t.type == ThreatType.escapeCapsule).toList();

void stepUntilCaps(_Harness c, int n, int max) {
  for (var i = 0; i < max && caps(c).length < n; i++) {
    c.update(0.01);
  }
}

void swipe(_Harness c, Offset posPt) {
  c.onTouchDown(1, posPt, _kFieldH, ms(0));
  c.onTouchMove(1, const Offset(360, 250), _kFieldH, ms(40));
  c.onTouchUp(1, const Offset(360, 250), _kFieldH, ms(41));
}

void expectRemoved(_Harness c) {
  expect(caps(c), isEmpty);
  expect(c.health.quarters, 14);
  expect(c.health.events, isEmpty);
  expect(c.capsuleEffects.single.kind, CapsuleEffectKind.destroyed);
}

void main() {
  test('AC1: посадка капсулы начисляет четверть шкалы', () {
    final c = make();
    c.put(ThreatType.escapeCapsule, const Offset(0.469, 0.5),
        const Offset(0, -1));
    c.onTouchDown(1, const Offset(469, 500), _kFieldH, ms(0));
    var guided = false;
    for (var i = 0; i < 200 && c.health.quarters == 14; i++) {
      c.onTouchMove(1, const Offset(471 + i * 2, 500), _kFieldH, ms(20 * i));
      guided = guided || c.isGuided(caps(c).single);
      c.update(0.02);
    }
    expect(guided, isTrue);
    expect(c.health.quarters, 15);
    expect(c.asteroids, isEmpty);
    expect(c.health.events.single.kind, ImpactKind.capsule);
    expect(c.impacts, 0);
    expect(c.capsuleEffects.single.kind, CapsuleEffectKind.landed);
    expect(c.capsuleEffects.single.healedQuarters, 1);
    expect(c.flashes, isEmpty);
  });

  test('AC2: быстрый свайп снимает капсулу с поля', () {
    final c = make();
    c.put(ThreatType.escapeCapsule, _p);
    swipe(c, const Offset(300, 250));
    expectRemoved(c);
    for (var i = 0; i < 6; i++) {
      c.update(0.1);
    }
    expect(c.capsuleEffects, isEmpty);
  });

  test('AC3: контакт капсулы с астероидом уничтожает обоих', () {
    final c = make();
    c.put(ThreatType.asteroid, _p);
    c.put(ThreatType.escapeCapsule, const Offset(0.36, 0.25));
    c.update(0.01);
    expect(c.asteroids, isEmpty);
    expectRemoved(c);

    final c2 = make();
    c2.put(ThreatType.asteroid, _p, const Offset(-1, 0));
    c2.put(ThreatType.escapeCapsule, const Offset(0.36, 0.25));
    c2.update(0.01);
    expect(c2.asteroids, isEmpty);
    expectRemoved(c2);
  });

  test('внешнее кольцо: касание вне зоны не ведёт капсулу', () {
    final c = make();
    final cap = c.put(ThreatType.escapeCapsule, _p);
    final v0 = cap.sim.velocity;
    c.onTouchDown(1, const Offset(350, 250), _kFieldH, ms(0));
    c.onTouchMove(1, const Offset(400, 250), _kFieldH, ms(40));
    expect(caps(c), hasLength(1));
    expect(cap.sim.velocity, equals(v0));
    expect(c.isGuided(cap), isFalse);
  });

  test('ускорение после ведения снимает капсулу ударом', () {
    final c = make();
    c.put(ThreatType.escapeCapsule, _p);
    c.onTouchDown(1, const Offset(300, 250), _kFieldH, ms(0));
    for (var i = 0; i < 5; i++) {
      c.onTouchMove(1, Offset(300, 250 + 4 * (i + 1)), _kFieldH, ms(20 * i));
    }
    c.onTouchMove(1, const Offset(300, 170), _kFieldH, ms(150));
    expectRemoved(c);
  });

  test('два пальца на капсуле: силовой толчок снимает её', () {
    final c = make();
    c.put(ThreatType.escapeCapsule, _p);
    c.onTouchDown(1, const Offset(280, 250), _kFieldH, ms(0));
    c.onTouchDown(2, const Offset(320, 250), _kFieldH, ms(100));
    expectRemoved(c);

    final c2 = make();
    c2.put(ThreatType.escapeCapsule, _p);
    c2.onTouchDown(1, const Offset(280, 250), _kFieldH, ms(0));
    c2.onTouchDown(2, const Offset(320, 250), _kFieldH, ms(200));
    expect(caps(c2), hasLength(1));
  });

  test('нажатие и отпускание в P без движения не снимает капсулу', () {
    final c = make();
    final cap = c.put(ThreatType.escapeCapsule, _p);
    final v0 = cap.sim.velocity;
    c.onTouchDown(1, const Offset(300, 250), _kFieldH, ms(0));
    c.onTouchUp(1, const Offset(300, 250), _kFieldH, ms(41));
    expect(caps(c), hasLength(1));
    expect(cap.sim.velocity, equals(v0));
    expect(c.tryDeflect(_p, const Offset(0, -1)), isFalse);
  });

  test('перекрытие зон: капсула не отбивается, астероид ведётся', () {
    final c = make();
    final ast = c.put(ThreatType.asteroid, _p);
    c.put(ThreatType.escapeCapsule, const Offset(0.36, 0.25));
    expect(c.onTouchDown(1, const Offset(340, 250), _kFieldH, ms(0)),
        isFalse);
    expect(c.tryDeflect(const Offset(0.34, 0.25), const Offset(0, -1)),
        isTrue);
    expect(caps(c), hasLength(1));
    expect(caps(c).single.sim.velocity, equals(ast.sim.velocity));
    expect(ast.sim.velocity.dy, lessThan(0));
  });

  test('giant и giantFragment не уничтожаются капсулой', () {
    for (final type in [ThreatType.giant, ThreatType.giantFragment]) {
      final c = make();
      final obj = c.put(type, _p);
      c.put(ThreatType.escapeCapsule, const Offset(0.36, 0.25));
      c.update(0.01);
      expect(c.asteroids.single, same(obj));
      expect(c.health.quarters, 14);
    }
  });

  test('Луна не влияет на капсулу', () {
    final c = make();
    c.put(ThreatType.escapeCapsule, c.moonPosition!);
    c.update(0.01);
    expect(caps(c), hasLength(1));
    expect(c.health.quarters, 14);
    expect(c.moonImpacts, 0);
    expect(c.health.events, isEmpty);
  });

  test('полная шкала: посадка не начисляет четвертей', () {
    final c = make(quarters: 20);
    c.put(ThreatType.escapeCapsule, const Offset(0.54, 0.5));
    c.update(0.01);
    expect(c.health.quarters, 20);
    expect(c.asteroids, isEmpty);
    expect(c.capsuleEffects.single.kind, CapsuleEffectKind.landed);
    expect(c.capsuleEffects.single.healedQuarters, 0);
  });

  test('нулевая шкала на том же шаге: поражение', () {
    final c = make(quarters: 4);
    c.put(ThreatType.escapeCapsule, const Offset(0.54, 0.5));
    c.put(ThreatType.asteroid, const Offset(1.06, 0.5),
        const Offset(-1, 0));
    c.update(0.01);
    expect(c.health.quarters, 0);
    expect(c.state, RoundState.defeat);
    expect(c.health.events, hasLength(1));
    expect(c.asteroids, isEmpty);
  });

  test('расписание появления капсул', () {
    final c = make(capsules: [24, 48]);
    c.roundElapsed = 23.9;
    c.update(0.01);
    expect(caps(c), isEmpty);

    c.roundElapsed = 24;
    stepUntilCaps(c, 1, 10);
    expect(caps(c), hasLength(1));

    c.roundElapsed = 48;
    stepUntilCaps(c, 2, 10);
    expect(caps(c), hasLength(2));
    for (var i = 0; i < 20; i++) {
      c.update(0.01);
    }
    expect(caps(c), hasLength(2));
  });

  test('лимит объектов на поле откладывает спавн капсулы', () {
    final c = make(capsules: [24]);
    final center = _earthC;
    for (var i = 0; i < 6; i++) {
      final pos = const [
        Offset(0.15, 0.15),
        Offset(0.15, 0.85),
        Offset(1.45, 0.15),
        Offset(1.45, 0.85),
        Offset(0.15, 0.5),
        Offset(1.45, 0.5),
      ][i];
      c.put(ThreatType.asteroid, pos, (center - pos).normalized());
    }
    c.roundElapsed = 24;
    c.update(0.01);
    expect(caps(c), isEmpty);

    final first = c.asteroids.first;
    first.sim.position = const Offset(0.54, 0.5);
    first.sim.velocity = Offset(c.asteroids.first.sim.targetSpeed, 0);
    stepUntilCaps(c, 1, 20);
    expect(caps(c), hasLength(1));

    final c2 = make(capsules: [24]);
    c2.roundElapsed = 55;
    c2.update(0.01);
    expect(caps(c2), isEmpty);
  });

  test('запас времени: посадка не быстрее 3 секунд', () {
    for (final aspect in [1.6, 1.0, 0.75]) {
      final radius = 0.253 * math.min(aspect, 1.0);
      for (var seed = 0; seed < 20; seed++) {
        final c = make(
          aspect: aspect,
          earthRadius: radius,
          seed: seed,
          capsules: [24],
        );
        c.roundElapsed = 24;
        stepUntilCaps(c, 1, 10);
        var time = 0.0;
        while (c.state == RoundState.playing &&
            caps(c).isNotEmpty &&
            time < 10) {
          c.update(0.02);
          time += 0.02;
        }
        if (c.health.events.any((e) => e.kind == ImpactKind.capsule)) {
          expect(time, greaterThanOrEqualTo(3.0),
              reason: 'aspect=$aspect seed=$seed');
        }
      }
    }
  });

  test('рестарт сбрасывает капсулы и захваты', () {
    final c = make(capsules: [24]);
    c.roundElapsed = 24;
    stepUntilCaps(c, 1, 10);
    expect(caps(c), hasLength(1));
    caps(c).single.sim.position = _p;
    swipe(c, const Offset(300, 250));

    c.put(ThreatType.escapeCapsule, _p);
    c.onTouchDown(2, const Offset(300, 250), _kFieldH, ms(0));
    c.reset();
    expect(caps(c), isEmpty);
    expect(c.capsuleEffects, isEmpty);
    expect(c.health.quarters, 20);
    expect(
        c.onTouchMove(2, const Offset(302, 250), _kFieldH, ms(20)),
        isFalse);

    c.roundElapsed = 24;
    stepUntilCaps(c, 1, 10);
    expect(caps(c), hasLength(1));
  });

  test('подкрепления: только астероиды и гиганты', () {
    final types = <ThreatType>{};
    for (var seed = 0; seed < 40; seed++) {
      final c = _Harness(
        health: PlanetHealth(initialQuarters: 14),
        rng: math.Random(seed),
      );
      c.attachField(aspect: 1.6, earthRadius: 0.25);
      c.roundElapsed = 17.99;
      c.update(0.02);
      if (c.asteroids.isNotEmpty) {
        types.add(c.asteroids.last.type);
      }
    }
    expect(types, {ThreatType.asteroid, ThreatType.giant});
  });

  test('свип гиганта: фрагменты, капсула остаётся', () {
    final c = make();
    c.put(ThreatType.giant, _p);
    c.put(ThreatType.escapeCapsule, const Offset(1.3, 0.8));
    swipe(c, const Offset(300, 250));
    expect(
        c.asteroids.where((t) => t.type == ThreatType.giant), isEmpty);
    expect(
        c.asteroids.where((t) => t.type == ThreatType.giantFragment).length,
        anyOf(3, 4));
    expect(caps(c), hasLength(1));
  });

  test('капсула: радиус тела и зона отбивания', () {
    final c = make();
    final sim = c.createSim(ThreatType.escapeCapsule);
    expect(sim.asteroidRadius, closeTo(0.042, 1e-9));
    expect(c.hitRadiusFor(TrackedAsteroid(sim, type: ThreatType.escapeCapsule)),
        closeTo(0.068, 1e-9));
  });
}
