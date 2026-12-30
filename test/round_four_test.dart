/// Тесты раунда 4 «Хрупкие гиганты» (US-04, issue #8): раскол гиганта
/// резким ударом, плавное ведение без разрушения, дробный урон 1/4
/// звезды от осколка в Землю или Луну, спавн/лимит объектов, рестарт,
/// цвета стадий Земли и виджет-тесты экрана.
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:g1/game/health/impact_kind.dart';
import 'package:g1/game/health/planet_health.dart';
import 'package:g1/game/pacing/round_pacing.dart';
import 'package:g1/game/round2/round_two_controller.dart';
import 'package:g1/game/round3/round_three_controller.dart';
import 'package:g1/game/round4/giant_touch.dart';
import 'package:g1/game/round4/round_four_controller.dart';
import 'package:g1/main.dart';
import 'package:g1/ui/asteroid_layer.dart';
import 'package:g1/ui/earth_view.dart';
import 'package:g1/ui/moon_layer.dart';
import 'package:g1/ui/round_four_screen.dart';
import 'package:g1/ui/round_two_layer.dart';
import 'package:g1/ui/round_two_screen.dart';

// ── Хелперы ──────────────────────────────────────────────────────────

RoundFourController make({int seed = 11, PlanetHealth? health}) {
  final c = RoundFourController(
    health: health ?? PlanetHealth(),
    rng: math.Random(seed),
  );
  c.attachField(aspect: 1.6, earthRadius: 0.25);
  return c;
}

List<TrackedAsteroid> ofType(RoundFourController c, ThreatType type) =>
    c.asteroids.where((a) => a.type == type).toList();

Duration ms(int v) => Duration(milliseconds: v);

const spots = <Offset>[
  Offset(0.15, 0.15),
  Offset(0.15, 0.85),
  Offset(1.45, 0.15),
  Offset(1.45, 0.85),
  Offset(0.15, 0.5),
  Offset(1.45, 0.5),
];

void park(RoundFourController c, {TrackedAsteroid? except}) {
  for (var i = 0; i < c.asteroids.length; i++) {
    final a = c.asteroids[i];
    if (except != null && identical(a, except)) continue;
    a.sim.position = spots[i % 6];
    final dir = a.sim.earthCenter - a.sim.position;
    a.sim.velocity = dir / dir.distance * a.sim.targetSpeed;
  }
}

TrackedAsteroid readyGiant(RoundFourController c) {
  final giant = ofType(c, ThreatType.giant).first;
  park(c, except: giant);
  giant.sim.position = const Offset(0.3, 0.25);
  giant.sim.velocity = Offset(c.asteroids.first.sim.targetSpeed, 0);
  return giant;
}

void split(RoundFourController c, {int pointer = 1}) {
  final giant = readyGiant(c);
  c.onTouchDown(pointer, const Offset(300, 250), 1000, ms(0));
  c.onTouchMove(pointer, const Offset(360, 250), 1000, ms(40));
  c.onTouchUp(pointer, const Offset(360, 250), 1000, ms(41));
}

double normAngle(double d) {
  var a = (d + math.pi) % (2 * math.pi);
  if (a < 0) a += 2 * math.pi;
  return a - math.pi;
}

void runTo(RoundFourController c, double sec) {
  while (c.roundElapsed < sec) {
    park(c);
    c.update(0.1);
  }
}

// ── Тесты контроллера ────────────────────────────────────────────────

void main() {
  test('старт: 2 астероида, 1 гигант, isIntro false, remainingSec 60, радиус гиганта', () {
    final c = make();
    expect(c.asteroids, hasLength(3));
    expect(ofType(c, ThreatType.asteroid), hasLength(2));
    expect(ofType(c, ThreatType.giant), hasLength(1));
    expect(c.isIntro, isFalse);
    expect(c.remainingSec, closeTo(60, 1e-9));
    expect(
      ofType(c, ThreatType.giant).first.sim.asteroidRadius,
      closeTo(0.082, 1e-9),
    );
  });

  test('AC1: резкий свайп раскалывает гиганта на 3–4 осколка', () {
    final c = make();
    split(c);
    expect(ofType(c, ThreatType.giant), isEmpty);
    final fragments = ofType(c, ThreatType.giantFragment);
    expect(fragments.length, anyOf(3, 4));
    for (final f in fragments) {
      expect(f.sim.asteroidRadius, closeTo(0.026, 1e-9));
    }
    final angles = fragments
        .map((f) => math.atan2(f.sim.velocity.dy, f.sim.velocity.dx))
        .toList();
    for (var i = 0; i < angles.length; i++) {
      for (var j = i + 1; j < angles.length; j++) {
        expect(normAngle(angles[i] - angles[j]).abs(), greaterThan(0.5));
      }
    }
    final before = fragments.map((f) => f.sim.position).toList();
    for (var i = 0; i < 10; i++) c.update(0.02);
    expect(ofType(c, ThreatType.giantFragment), hasLength(fragments.length));
    for (var k = 0; k < fragments.length; k++) {
      final p = fragments[k].sim.position;
      expect(p, isNot(equals(before[k])));
      expect(p.dx, inInclusiveRange(-0.03, 1.63));
      expect(p.dy, inInclusiveRange(-0.03, 1.03));
    }
  });

  test('для seed 0..39 множество количеств осколков равно {3, 4}', () {
    final counts = <int>{};
    for (var seed = 0; seed < 40; seed++) {
      final c = make(seed: seed);
      split(c);
      counts.add(ofType(c, ThreatType.giantFragment).length);
    }
    expect(counts, {3, 4});
  });

  test('AC2: плавное отведение меняет траекторию без раскола', () {
    final c = make();
    final giant = readyGiant(c);
    c.onTouchDown(1, const Offset(300, 250), 1000, ms(0));
    var pt = const Offset(300, 250);
    for (var i = 0; i < 25; i++) {
      pt = pt + const Offset(0, 4);
      c.onTouchMove(1, pt, 1000, ms((i + 1) * 20));
      c.update(0.02);
    }
    c.onTouchUp(1, pt, 1000, ms(500));
    expect(ofType(c, ThreatType.giant), isNotEmpty);
    expect(identical(ofType(c, ThreatType.giant).first, giant), isTrue);
    expect(ofType(c, ThreatType.giantFragment), isEmpty);
    expect(giant.sim.velocity.dy, greaterThan(giant.sim.velocity.dx.abs()));
    expect(
      giant.sim.velocity.distance,
      closeTo(giant.sim.targetSpeed, 1e-6),
    );
    expect(c.deflections, 1);
  });

  test('граница: 44 pt за 50 мс — ведение, 45 pt за 50 мс — раскол', () {
    final c1 = make();
    final giant1 = readyGiant(c1);
    c1.onTouchDown(1, const Offset(300, 250), 1000, ms(0));
    c1.onTouchMove(1, const Offset(344, 250), 1000, ms(50));
    expect(ofType(c1, ThreatType.giant), isNotEmpty);
    expect(c1.isGuided(giant1), isTrue);

    final c2 = make();
    readyGiant(c2);
    c2.onTouchDown(1, const Offset(300, 250), 1000, ms(0));
    c2.onTouchMove(1, const Offset(345, 250), 1000, ms(50));
    expect(ofType(c2, ThreatType.giant), isEmpty);
    expect(ofType(c2, ThreatType.giantFragment), hasLength(anyOf(3, 4)));
  });

  test('рывок после ведения раскалывает гиганта', () {
    final c = make();
    readyGiant(c);
    c.onTouchDown(1, const Offset(300, 250), 1000, ms(0));
    var pt = const Offset(300, 250);
    for (var i = 0; i < 5; i++) {
      pt = pt + const Offset(0, 4);
      c.onTouchMove(1, pt, 1000, ms((i + 1) * 20));
    }
    c.onTouchMove(1, pt + const Offset(0, 100), 1000, ms(150));
    expect(ofType(c, ThreatType.giant), isEmpty);
    expect(ofType(c, ThreatType.giantFragment), hasLength(anyOf(3, 4)));
  });

  test('нажатие и отпускание без движения: скорость и счётчики не меняются', () {
    final c = make();
    final giant = readyGiant(c);
    final v0 = giant.sim.velocity;
    c.onTouchDown(1, const Offset(300, 250), 1000, ms(0));
    c.onTouchUp(1, const Offset(300, 250), 1000, ms(80));
    expect(giant.sim.velocity, equals(v0));
    expect(ofType(c, ThreatType.giantFragment), isEmpty);
    expect(c.deflections, 0);
  });

  test('два пальца на гиганте: 100 мс — раскол, 200 мс — гигант цел', () {
    final c1 = make();
    readyGiant(c1);
    c1.onTouchDown(1, const Offset(280, 250), 1000, ms(0));
    c1.onTouchDown(2, const Offset(320, 250), 1000, ms(100));
    expect(ofType(c1, ThreatType.giant), isEmpty);

    final c2 = make();
    readyGiant(c2);
    c2.onTouchDown(1, const Offset(280, 250), 1000, ms(0));
    c2.onTouchDown(2, const Offset(320, 250), 1000, ms(200));
    expect(ofType(c2, ThreatType.giant), hasLength(1));
  });

  test('AC3 Земля: осколок снимает ровно 1/4 звезды, kind fragment', () {
    final c = make();
    split(c);
    final f = ofType(c, ThreatType.giantFragment).first;
    park(c, except: f);
    f.sim.position = c.earthCenter - const Offset(0.26, 0);
    f.sim.velocity = Offset(c.asteroids.first.sim.targetSpeed, 0);
    c.update(0.01);
    expect(c.health.quarters, 19);
    expect(c.health.starFill(4), 3);
    final last = c.health.events.last;
    expect(last.kind, ImpactKind.fragment);
    expect(last.isMoonImpact, isFalse);
  });

  test('AC3 Луна: осколок в Луну снимает 1/4 звезды, isMoonImpact true', () {
    final c = make();
    split(c);
    final f = ofType(c, ThreatType.giantFragment).first;
    park(c, except: f);
    f.sim.position = c.moonPosition + const Offset(0.05, 0);
    f.sim.velocity = Offset(c.asteroids.first.sim.targetSpeed, 0);
    c.update(0.01);
    expect(c.health.quarters, 19);
    expect(c.health.events.last.kind, ImpactKind.fragment);
    expect(c.health.events.last.isMoonImpact, isTrue);
    expect(c.impacts, 0);
    expect(c.moonImpacts, 1);
  });

  test('целый гигант: попадание в Землю и Луну — kind giant, 16 четвертей', () {
    final c1 = make();
    final g1 = readyGiant(c1);
    g1.sim.position = c1.earthCenter - const Offset(0.28, 0);
    c1.update(0.01);
    expect(c1.health.quarters, 16);
    expect(c1.health.events.last.kind, ImpactKind.giant);

    final c2 = make();
    final g2 = readyGiant(c2);
    g2.sim.position = c2.moonPosition + const Offset(0.07, 0);
    c2.update(0.01);
    expect(c2.health.quarters, 16);
    expect(c2.health.events.last.isMoonImpact, isTrue);
  });

  test('спавн и лимит объектов по ходу раунда', () {
    final c = make();
    runTo(c, 21.5);
    expect(c.asteroids, hasLength(3));
    runTo(c, 22.2);
    expect(c.asteroids, hasLength(4));
    expect(ofType(c, ThreatType.giant), hasLength(2));

    split(c, pointer: 1);
    split(c, pointer: 2);
    expect(c.asteroids.length, greaterThanOrEqualTo(8));

    runTo(c, 44.5);
    expect(c.asteroids.length, 8);
    expect(ofType(c, ThreatType.giant), isEmpty);

    while (c.asteroids.length > 5) {
      final frag = ofType(c, ThreatType.giantFragment).first;
      park(c, except: frag);
      frag.sim.position = c.earthCenter - const Offset(0.26, 0);
      frag.sim.velocity = Offset(c.asteroids.first.sim.targetSpeed, 0);
      c.update(0.01);
    }
    park(c);
    c.update(0.01);
    expect(c.asteroids, hasLength(6));
    expect(ofType(c, ThreatType.giant), hasLength(1));
  });

  test('рестарт: состав, isGuided false, move возвращает false, quarters 20', () {
    final c = make();
    readyGiant(c);
    c.onTouchDown(1, const Offset(300, 250), 1000, ms(0));
    c.reset();
    expect(ofType(c, ThreatType.asteroid), hasLength(2));
    expect(ofType(c, ThreatType.giant), hasLength(1));
    for (final a in c.asteroids) {
      expect(c.isGuided(a), isFalse);
    }
    expect(c.onTouchMove(1, const Offset(360, 250), 1000, ms(40)), isFalse);
    expect(c.health.quarters, 20);
  });

  // ── Земля ──────────────────────────────────────────────────────────

  test('earthBaseColors: соседние стадии почти совпадают, 20 и 19 различаются', () {
    for (var q = 20; q >= 2; q--) {
      final a = earthBaseColors(PlanetHealth(initialQuarters: q));
      final b = earthBaseColors(PlanetHealth(initialQuarters: q - 1));
      for (final pair in [
        (a.light, b.light),
        (a.dark, b.dark),
      ]) {
        expect((pair.$1.red - pair.$2.red).abs(), lessThan(0.17));
        expect((pair.$1.green - pair.$2.green).abs(), lessThan(0.17));
        expect((pair.$1.blue - pair.$2.blue).abs(), lessThan(0.17));
      }
    }
    final full = earthBaseColors(PlanetHealth(initialQuarters: 20));
    final hit = earthBaseColors(PlanetHealth(initialQuarters: 19));
    expect(full.light, isNot(equals(hit.light)));
    expect(full.dark, isNot(equals(hit.dark)));
    expect(earthLandColor(PlanetHealth(initialQuarters: 20)),
        isNot(equals(earthLandColor(PlanetHealth(initialQuarters: 19)))));
  });

  // ── Виджет-тесты экрана ────────────────────────────────────────────

  Future<RoundFourController> pumpRoundFour(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final controller = RoundFourController(
      health: PlanetHealth(),
      rng: math.Random(5),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RoundFourScreen(health: controller.health, controller: controller),
      ),
    );
    return controller;
  }

  Offset toScreen(WidgetTester tester, Finder layer, Offset fieldPosition) {
    return tester.getTopLeft(layer) +
        fieldPosition * tester.getSize(layer).height;
  }

  testWidgets('AC1 экран: резкий свайп раскалывает гиганта, осколки летят',
      (tester) async {
    final controller = await pumpRoundFour(tester);
    final layer = find.byType(RoundTwoLayer);

    final giant = ofType(controller, ThreatType.giant).first;
    giant.sim.position = const Offset(0.25, 0.25);
    giant.sim.velocity = Offset(controller.asteroids.first.sim.targetSpeed, 0);
    controller.asteroids[0].sim.position = const Offset(0.15, 0.85);
    controller.asteroids[0].sim.velocity =
        Offset(0, controller.asteroids[0].sim.targetSpeed);
    controller.asteroids[1].sim.position = const Offset(1.2, 0.85);
    controller.asteroids[1].sim.velocity =
        Offset(0, controller.asteroids[1].sim.targetSpeed);

    final g = await tester.createGesture(pointer: 1);
    await g.down(toScreen(tester, layer, const Offset(0.25, 0.25)),
        timeStamp: ms(0));
    await g.moveBy(const Offset(60, 0), timeStamp: ms(40));
    await g.up(timeStamp: ms(41));
    await tester.pump();

    expect(ofType(controller, ThreatType.giant), isEmpty);
    final fragments = ofType(controller, ThreatType.giantFragment);
    expect(fragments.length, anyOf(3, 4));

    final before = fragments.map((f) => f.sim.position).toList();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    for (var k = 0; k < fragments.length; k++) {
      expect(fragments[k].sim.position, isNot(equals(before[k])));
    }
  });

  testWidgets('AC2 экран: плавное ведение гиганта без раскола', (tester) async {
    final controller = await pumpRoundFour(tester);
    final layer = find.byType(RoundTwoLayer);

    final giant = ofType(controller, ThreatType.giant).first;
    giant.sim.position = const Offset(0.25, 0.25);
    giant.sim.velocity = Offset(controller.asteroids.first.sim.targetSpeed, 0);
    controller.asteroids[0].sim.position = const Offset(0.15, 0.85);
    controller.asteroids[0].sim.velocity =
        Offset(0, controller.asteroids[0].sim.targetSpeed);
    controller.asteroids[1].sim.position = const Offset(1.2, 0.85);
    controller.asteroids[1].sim.velocity =
        Offset(0, controller.asteroids[1].sim.targetSpeed);

    final g = await tester.createGesture(pointer: 1);
    await g.down(toScreen(tester, layer, const Offset(0.25, 0.25)),
        timeStamp: ms(0));
    var offset = const Offset(0, 10);
    for (var i = 0; i < 6; i++) {
      await g.moveBy(offset, timeStamp: ms((i + 1) * 50));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await g.up(timeStamp: ms(350));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(ofType(controller, ThreatType.giant), hasLength(1));
    expect(ofType(controller, ThreatType.giantFragment), isEmpty);
    expect(giant.sim.velocity.dy, greaterThan(giant.sim.velocity.dx.abs()));
  });

  testWidgets('палец 1 ведёт гиганта, палец 2 свайпает астероид: deflections 2',
      (tester) async {
    final controller = await pumpRoundFour(tester);
    final layer = find.byType(RoundTwoLayer);

    final giant = ofType(controller, ThreatType.giant).first;
    giant.sim.position = const Offset(0.25, 0.25);
    giant.sim.velocity = Offset(controller.asteroids.first.sim.targetSpeed, 0);
    controller.asteroids[0].sim.position = const Offset(0.15, 0.85);
    controller.asteroids[0].sim.velocity =
        Offset(0, controller.asteroids[0].sim.targetSpeed);
    controller.asteroids[1].sim.position = const Offset(1.2, 0.85);
    controller.asteroids[1].sim.velocity =
        Offset(0, controller.asteroids[1].sim.targetSpeed);

    final g1 = await tester.createGesture(pointer: 1);
    await g1.down(toScreen(tester, layer, const Offset(0.25, 0.25)),
        timeStamp: ms(0));
    await g1.moveBy(const Offset(0, 10), timeStamp: ms(50));
    await g1.moveBy(const Offset(0, 10), timeStamp: ms(100));

    final g2 = await tester.createGesture(pointer: 2);
    await g2.down(toScreen(tester, layer, const Offset(1.2, 0.85)),
        timeStamp: ms(120));
    await g2.moveBy(const Offset(0, -60), timeStamp: ms(160));
    await tester.pump();

    expect(controller.deflections, 2);
    final asteroid = controller.asteroids
        .firstWhere((a) => a.type == ThreatType.asteroid);
    expect(asteroid.sim.velocity.dy, lessThan(0));
    expect(ofType(controller, ThreatType.giantFragment), isEmpty);

    await g1.up(timeStamp: ms(200));
    await g2.up(timeStamp: ms(210));
  });

  testWidgets('переходы G1App: раунды 1–3 → RoundFourScreen, здоровье общее',
      (tester) async {
    await tester.pumpWidget(const G1App());

    final first = tester.widget<AsteroidLayer>(find.byType(AsteroidLayer));
    final controller1 = first.controller;
    controller1.roundElapsed = controller1.pacing.durationSec - 0.02;
    await pumpUntil(
      tester,
      () => find.byType(RoundTwoScreen).evaluate().isNotEmpty,
      maxFrames: 5,
    );
    expect(find.byType(RoundTwoScreen), findsOneWidget);

    final second = tester.widget<RoundTwoLayer>(find.byType(RoundTwoLayer));
    final controller2 = second.controller;
    controller2.roundElapsed = controller2.pacing.durationSec - 0.02;
    await pumpUntil(
      tester,
      () => find.byType(RoundThreeScreen).evaluate().isNotEmpty,
      maxFrames: 5,
    );
    expect(find.byType(RoundThreeScreen), findsOneWidget);

    final thirdLayer =
        tester.widget<RoundTwoLayer>(find.byType(RoundTwoLayer));
    final controller3 = thirdLayer.controller as RoundThreeController;
    controller3.introElapsed = 4;
    controller3.roundElapsed = controller3.pacing.durationSec - 0.02;
    await pumpUntil(
      tester,
      () => find.byType(RoundFourScreen).evaluate().isNotEmpty,
      maxFrames: 5,
    );

    expect(find.byType(RoundFourScreen), findsOneWidget);
    final fourLayer =
        tester.widget<RoundTwoLayer>(find.byType(RoundTwoLayer));
    expect(fourLayer.controller, isA<RoundFourController>());
    expect(fourLayer.controller.health, same(controller3.health));
    expect(find.text('Хрупкие гиганты'), findsOneWidget);
  });
}
