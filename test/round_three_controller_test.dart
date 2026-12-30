import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter_test/flutter_test.dart';

import 'package:g1/game/health/planet_health.dart';
import 'package:g1/game/pacing/round_pacing.dart';
import 'package:g1/game/pacing/rounds.dart';
import 'package:g1/game/pacing/threat_type.dart';
import 'package:g1/game/round1/asteroid_sim.dart';
import 'package:g1/game/round2/round_two_controller.dart';
import 'package:g1/game/round3/moon_orbit.dart';
import 'package:g1/game/round3/round_three_controller.dart';

RoundThreeController makeController({
  PlanetHealth? health,
  double aspect = 1.6,
  double earthRadius = 0.253,
}) {
  final controller = RoundThreeController(
    health: health ?? PlanetHealth(),
    rng: math.Random(11),
  );
  controller.attachField(aspect: aspect, earthRadius: earthRadius);
  return controller;
}

/// Безопасные точки поля (далеко от Земли и друг от друга).
const safeSpots = <Offset>[
  Offset(0.15, 0.15),
  Offset(1.45, 0.15),
  Offset(0.15, 0.85),
  Offset(1.45, 0.85),
];

/// Расставляет астероидов по безопасным точкам с курсом от Земли,
/// чтобы за время прогона никто не упал и ни с кем не столкнулся.
void park(RoundThreeController c, {TrackedAsteroid? except}) {
  for (var i = 0; i < c.asteroids.length; i++) {
    final tracked = c.asteroids[i];
    if (identical(tracked, except)) continue;
    final sim = tracked.sim;
    final spot = safeSpots[i % safeSpots.length];
    sim.position = spot;
    final away = spot - sim.earthCenter;
    sim.velocity = away / away.distance * sim.targetSpeed;
  }
}

/// Прогоняет заставку: шагает по 0.05, пока идёт [isIntro].
void finishIntro(RoundThreeController c) {
  while (c.isIntro) {
    c.update(0.05);
  }
}

/// Ставит первый астероид на курс в Луну с близкой дистанции.
void hitMoon(RoundThreeController c) {
  park(c);
  final sim = c.asteroids.first.sim;
  sim.position = c.moonPosition + const Offset(0.05, 0);
  sim.velocity = Offset(0, sim.targetSpeed);
  c.update(0.01);
}

void main() {
  group('AC1: стартовая заставка появления Луны', () {
    test('во время заставки время и астероиды заморожены, Луна движется', () {
      final c = makeController();
      expect(c.isIntro, isTrue);

      final asteroidPositions = c.asteroids.map((a) => a.sim.position).toList();
      final moonBefore = c.moonPosition;

      for (var i = 0; i < 39; i++) {
        c.update(0.1);
      }

      expect(c.remainingSec, 55);
      expect(c.roundElapsed, 0);
      for (var i = 0; i < c.asteroids.length; i++) {
        expect(c.asteroids[i].sim.position, asteroidPositions[i]);
      }
      expect(c.moonPosition, isNot(moonBefore));
      expect(
        c.tryDeflect(c.asteroids.first.sim.position, const Offset(0, -1)),
        isFalse,
      );

      c.update(0.2);
      expect(c.isIntro, isFalse);
      expect(c.remainingSec, closeTo(54.9, 1e-6));
    });
  });

  group('AC2: гравитационное влияние Луны', () {
    test('физика: пролёт мимо Луны заметно искривляет траекторию', () {
      const aspect = 1.6;
      const earthRadius = 0.253;
      final growth = LinearSpeedGrowth(toPercent: 0, durationSec: 55);
      final moon = MoonOrbit(aspect: aspect, introSec: 4);
      final moonCenter = moon.orbitPosition(0);

      final withMoon = AsteroidSim(
        fieldAspect: aspect,
        earthRadius: earthRadius,
        asteroidRadius: 0.045,
        baseSpeed: 0.24,
        growth: growth,
      );
      withMoon.position = const Offset(1.38, 0.2);
      withMoon.velocity = const Offset(0, 0.24);

      final withoutMoon = AsteroidSim(
        fieldAspect: aspect,
        earthRadius: earthRadius,
        asteroidRadius: 0.045,
        baseSpeed: 0.24,
        growth: growth,
      );
      withoutMoon.position = const Offset(1.38, 0.2);
      withoutMoon.velocity = const Offset(0, 0.24);

      final well = GravityWell(
        center: moonCenter,
        mu: MoonOrbit.moonMu,
        minDistance: 0.05,
      );

      for (var i = 0; i < 220; i++) {
        final d = (withMoon.position - moonCenter).distance;
        expect(d, greaterThan(0.0725));
        withMoon.update(0.01, extraGravity: well);
        withoutMoon.update(0.01);
      }

      final angle = math.acos(
        (withMoon.velocity.dot(withoutMoon.velocity)) /
            (withMoon.velocity.distance * withoutMoon.velocity.distance),
      );
      expect(angle * 180 / math.pi, greaterThanOrEqualTo(10));
      expect(withMoon.velocity.dx, lessThan(withoutMoon.velocity.dx));
      expect(withMoon.velocity.distance, closeTo(withoutMoon.velocity.distance, 1e-9));
    });

    test('контроллер: Луна притягивает астероид сильнее эталона без Луны', () {
      final c = makeController();
      finishIntro(c);

      final sim = c.asteroids.first.sim;
      sim.position = c.moonPosition + const Offset(0.12, 0);
      sim.velocity = Offset(0, sim.targetSpeed);

      final reference = AsteroidSim(
        fieldAspect: c.aspect,
        earthRadius: 0.253,
        asteroidRadius: RoundTwoController.asteroidRadius,
        baseSpeed: RoundTwoController.baseSpeed,
        growth: c.pacing.speedGrowth,
      );
      reference.position = sim.position;
      reference.velocity = sim.velocity;
      reference.elapsed = c.roundElapsed;

      c.update(0.05);
      reference.update(0.05);

      expect(sim.velocity.dx, lessThan(reference.velocity.dx));
    });

    test('демо: для aspect 4/3 и 16/9 астероид встречает Луну', () {
      for (final aspect in const <double>[4 / 3, 16 / 9]) {
        final c = makeController(aspect: aspect);
        finishIntro(c);

        var impactsBefore = c.moonImpacts;
        var met = false;
        var t = 0.0;
        while (t < 8.0) {
          park(c, except: c.asteroids.first);
          c.update(0.02);
          t += 0.02;
          final d = (c.asteroids.first.sim.position - c.moonPosition).distance;
          if (d <= 3 * c.orbit.moonRadius || c.moonImpacts == 1) {
            met = true;
            break;
          }
        }
        expect(impactsBefore, 0);
        expect(met, isTrue, reason: 'aspect $aspect: астероид не встретил Луну');
      }
    });
  });

  group('AC3: уязвимость Луны', () {
    test('попадание в Луну: −1 звезда, след удара и взрыв на поверхности', () {
      final c = makeController();
      finishIntro(c);
      expect(c.health.quarters, 20);

      hitMoon(c);

      expect(c.health.quarters, 16);
      expect(c.moonImpacts, 1);
      expect(c.impacts, 0);
      expect(c.asteroids, hasLength(1));
      expect(c.explosions.where((e) => e.onMoon), hasLength(1));
      expect(
        c.health.events.where((e) => e.isMoonImpact),
        hasLength(1),
      );

      for (var i = 0; i < 12; i++) {
        park(c);
        c.update(0.05);
      }
      expect(c.explosions, isEmpty);
      expect(c.health.events.where((e) => e.isMoonImpact), hasLength(1));
    });

    test('поражение: последняя звезда Луны заканчивает раунд', () {
      final c = makeController(health: PlanetHealth(initialQuarters: 4));
      finishIntro(c);

      hitMoon(c);

      expect(c.health.quarters, 0);
      expect(c.state, RoundState.defeat);

      final elapsed = c.roundElapsed;
      c.update(0.6);
      expect(c.explosions, isEmpty);
      expect(c.roundElapsed, elapsed);
    });

    test('удар по Земле: обычный кратер, Луна не задета', () {
      final c = makeController();
      finishIntro(c);

      final sim = c.asteroids.first.sim;
      sim.position = sim.earthCenter - const Offset(0.26, 0);
      c.update(0.01);

      expect(c.health.quarters, 16);
      expect(c.impacts, 1);
      expect(c.moonImpacts, 0);
      expect(c.health.events.where((e) => e.isMoonImpact), isEmpty);
      expect(c.explosions.where((e) => e.onMoon), isEmpty);
      expect(c.explosions.where((e) => !e.onMoon), hasLength(1));
    });

    test('одно списание: урон Луны и Земли не дублируется', () {
      final c = makeController(earthRadius: 0.34);
      finishIntro(c);

      final sim = c.asteroids.first.sim;
      final dir = (c.moonPosition - c.orbit.center);
      sim.position = c.orbit.center + dir / dir.distance * 0.345;
      c.update(0.01);

      expect(c.health.quarters, 16);
      expect(c.health.events, hasLength(1));
    });

    test('спавн: за 45 секунд не более 4 астероидов, после удара счёт не растёт', () {
      final c = makeController();
      finishIntro(c);

      var t = 0.0;
      while (c.roundElapsed < 45.1 && t < 60) {
        park(c);
        c.update(0.1);
        t += 0.1;
      }
      expect(c.asteroids.length, lessThanOrEqualTo(4));

      hitMoon(c);
      final countAfterHit = c.asteroids.length;

      var t2 = 0.0;
      while (t2 < 2.0) {
        park(c);
        c.update(0.1);
        t2 += 0.1;
      }
      expect(c.asteroids.length, countAfterHit);
    });

    test('мультитач: два отбивания после заставки', () {
      final c = makeController();
      finishIntro(c);

      c.asteroids[0].sim.position = const Offset(0.3, 0.2);
      c.asteroids[1].sim.position = const Offset(1.3, 0.8);

      final ok1 = c.tryDeflect(const Offset(0.3, 0.2), const Offset(0, -1));
      final ok2 = c.tryDeflect(const Offset(1.3, 0.8), const Offset(1, 0));

      expect(ok1, isTrue);
      expect(ok2, isTrue);
      expect(c.deflections, 2);
    });

    test('reset после hitMoon: шкала, заставка и поле сбрасываются', () {
      final c = makeController();
      finishIntro(c);
      hitMoon(c);
      expect(c.health.quarters, 16);

      c.reset();

      expect(c.health.quarters, 20);
      expect(c.health.events, isEmpty);
      expect(c.explosions, isEmpty);
      expect(c.moonImpacts, 0);
      expect(c.isIntro, isTrue);
      expect(c.introElapsed, 0);
      expect(c.asteroids, hasLength(2));
    });

    test('повторный attachField не меняет орбиту и позиции', () {
      final c = makeController();
      finishIntro(c);

      final orbitBefore = c.orbit;
      final moonBefore = c.moonPosition;
      final positions = c.asteroids.map((a) => a.sim.position).toList();

      c.attachField(aspect: 1.6, earthRadius: 0.253);

      expect(identical(c.orbit, orbitBefore), isTrue);
      expect(c.moonPosition, moonBefore);
      for (var i = 0; i < c.asteroids.length; i++) {
        expect(c.asteroids[i].sim.position, positions[i]);
      }
    });
  });
}
