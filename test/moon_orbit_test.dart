import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:g1/game/round3/moon_orbit.dart';

void main() {
  for (final aspect in <double>[4 / 3, 16 / 9, 3 / 4]) {
    group('MoonOrbit, aspect = $aspect', () {
      final orbit = MoonOrbit(aspect: aspect);
      final earthRadius = 0.253 * orbit.scale;
      final center = orbit.center;

      test('старт за полем: Луна на радиусе входа и не пересекает поле', () {
        final p = orbit.introPosition(0);
        expect((p - center).distance, closeTo(orbit.entryRadius, 1e-9));

        final closest = Offset(
          p.dx.clamp(0.0, aspect),
          p.dy.clamp(0.0, 1.0),
        );
        expect((p - closest).distance, greaterThanOrEqualTo(orbit.moonRadius - 1e-9));
      });

      test('нет пересечения с Землёй на всей заставке', () {
        for (var t = 0.0; t <= 4; t += 0.02) {
          final p = orbit.introPosition(t);
          expect((p - center).distance, greaterThanOrEqualTo(earthRadius + orbit.moonRadius));
        }
      });

      test('Луна сближается, затем выходит на орбиту', () {
        expect(
          (orbit.introPosition(2) - center).distance,
          closeTo(orbit.captureRadius, 1e-9),
        );
        expect(
          (orbit.introPosition(4) - center).distance,
          closeTo(orbit.orbitRadius, 1e-9),
        );
      });

      test('стык заставки и орбиты без рывка', () {
        const h = 0.001;
        expect(
          (orbit.introPosition(4) - orbit.orbitPosition(0)).distance,
          lessThan(1e-9),
        );

        final introVel = (orbit.introPosition(4) - orbit.introPosition(4 - h)) / h;
        final orbitVel = (orbit.orbitPosition(h) - orbit.orbitPosition(0)) / h;
        expect((introVel - orbitVel).distance, lessThan(0.005));
      });

      test('орбита круговая, Луна внутри поля и периодична', () {
        for (var t = 0.0; t <= 55; t += 1) {
          final p = orbit.orbitPosition(t);
          expect((p - center).distance, closeTo(orbit.orbitRadius, 1e-9));
          expect(p.dx, greaterThanOrEqualTo(orbit.moonRadius));
          expect(p.dx, lessThanOrEqualTo(aspect - orbit.moonRadius));
          expect(p.dy, greaterThanOrEqualTo(orbit.moonRadius));
          expect(p.dy, lessThanOrEqualTo(1.0 - orbit.moonRadius));
        }

        final p0 = orbit.orbitPosition(0);
        final pPeriod = orbit.orbitPosition(MoonOrbit.periodSec);
        expect((pPeriod - p0).distance, lessThan(1e-9));
      });
    });
  }

  group('связка и демонстрационная встреча', () {
    test('linkArcOpacity: 0 на краях окна, около 1 в середине', () {
      final orbit = MoonOrbit(aspect: 16 / 9);
      expect(orbit.linkArcOpacity(1.9), closeTo(0.0, 1e-9));
      expect(orbit.linkArcOpacity(3.1), closeTo(0.0, 1e-9));
      expect(orbit.linkArcOpacity(2.5), closeTo(1.0, 1e-9));
    });

    test('в момент demoMeetSec Луна в правой точке орбиты', () {
      final orbit = MoonOrbit(aspect: 16 / 9);
      final expected = orbit.center + Offset(orbit.orbitRadius, 0);
      expect(
        (orbit.orbitPosition(MoonOrbit.demoMeetSec) - expected).distance,
        lessThan(1e-9),
      );
    });

    test('introSec 0 — introPosition(0) равно orbitPosition(0)', () {
      final orbit = MoonOrbit(aspect: 16 / 9, introSec: 0);
      expect(
        (orbit.introPosition(0) - orbit.orbitPosition(0)).distance,
        lessThan(1e-9),
      );
    });
  });
}
