/// Тесты экрана раунда 5 «Спасательные капсулы» (US-05, issue #9):
/// восстановление Земли при посадке, снятие капсулы ударом и контактом
/// с астероидом, мягкое ведение, цвета слоёв и переход G1App 4 → 5.
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:g1/game/health/impact_kind.dart';
import 'package:g1/game/health/planet_health.dart';
import 'package:g1/game/pacing/round_pacing.dart';
import 'package:g1/game/pacing/threat_type.dart';
import 'package:g1/game/round4/round_four_controller.dart';
import 'package:g1/game/round5/round_five_controller.dart';
import 'package:g1/main.dart';
import 'package:g1/ui/asteroid_layer.dart';
import 'package:g1/ui/capsule_fx_layer.dart';
import 'package:g1/ui/earth_view.dart';
import 'package:g1/ui/round_five_screen.dart';
import 'package:g1/ui/round_four_screen.dart';
import 'package:g1/ui/round_three_screen.dart';
import 'package:g1/ui/round_two_layer.dart';
import 'package:g1/ui/round_two_screen.dart';

// ── Хелперы ──────────────────────────────────────────────────────────

Duration ms(int v) => Duration(milliseconds: v);

Offset toScreen(WidgetTester tester, Finder layer, Offset fieldPosition) =>
    tester.getTopLeft(layer) + fieldPosition * tester.getSize(layer).height;

Future<void> pumpUntil(WidgetTester tester, bool Function() done,
    {int maxFrames = 100}) async {
  for (var i = 0; i < maxFrames && !done(); i++) {
    await tester.pump(ms(50));
  }
}

class _Harness extends RoundFiveController {
  _Harness({required super.health, super.pacing, super.rng});

  TrackedAsteroid put(
    ThreatType type,
    Offset position, [
    Offset dir = const Offset(1, 0),
  ]) {
    final sim = createSim(type)..position = position;
    sim.velocity = dir / dir.distance * sim.targetSpeed;
    final tracked = TrackedAsteroid(sim, type: type);
    addTracked(tracked);
    return tracked;
  }
}

Future<_Harness> pumpRoundFive(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final controller = _Harness(
    health: PlanetHealth(initialQuarters: 14),
    rng: math.Random(5),
    pacing: RoundPacing(
      roundNumber: 5,
      name: 'Спасательные капсулы',
      durationSec: 65,
      initialThreats: const {},
      maxObjectsOnScreen: 6,
      speedGrowth: const LinearSpeedGrowth(toPercent: 40, durationSec: 65),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: RoundFiveScreen(health: controller.health, controller: controller),
    ),
  );
  await tester.pump();
  return controller;
}

Object circleOf(Color c) => paints..something(
  (method, args) =>
      method == #drawCircle &&
      ((args[2] as Paint).color.toARGB32() & 0xFFFFFF) ==
          (c.toARGB32() & 0xFFFFFF),
);

Finder paintOf(Type t) =>
    find.descendant(of: find.byType(t), matching: find.byType(CustomPaint));

// ── Тесты ────────────────────────────────────────────────────────────

void main() {
  test('AC1: цвета 15 четвертей ближе к целой стадии, чем 14', () {
    double diff(Color a, Color b) =>
        (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
    final c14 = earthBaseColors(PlanetHealth(initialQuarters: 14));
    final c15 = earthBaseColors(PlanetHealth(initialQuarters: 15));
    final c16 = earthBaseColors(PlanetHealth(initialQuarters: 16));
    expect(diff(c15.light, c16.light), lessThan(diff(c14.light, c16.light)));
    expect(diff(c15.dark, c16.dark), lessThan(diff(c14.dark, c16.dark)));
  });

  test('AC1: посадка капсулы убирает трещину и делает их тоньше', () {
    final h = PlanetHealth();
    for (var i = 0; i < 13; i++) {
      h.applyImpact(ImpactKind.fragment, const Offset(0.3, -0.2));
    }
    expect(earthCrackCount(h), 15);
    final widthBefore = earthCrackWidthFactor(h);
    h.applyImpact(ImpactKind.capsule, const Offset(1, 0));
    expect(earthCrackCount(h), 14);
    expect(earthCrackWidthFactor(h), lessThan(widthBefore));
  });

  test('толщина и число трещин без событий', () {
    expect(earthCrackWidthFactor(PlanetHealth(initialQuarters: 5)),
        closeTo(0.022, 1e-9));
    expect(earthCrackWidthFactor(PlanetHealth(initialQuarters: 4)),
        closeTo(0.035, 1e-9));
    expect(earthCrackCount(PlanetHealth(initialQuarters: 3)), 7);
  });

  test('контакт осколка с Луной не добавляет трещин сверх стадии', () {
    final h = PlanetHealth(initialQuarters: 8);
    h.applyMoonImpact(ImpactKind.fragment, const Offset(1, 0));
    expect(earthCrackCount(h), 3);
  });

  // ── Виджет-тесты ───────────────────────────────────────────────────

  testWidgets('AC1 экран: посадка капсулы лечит Землю до 15 четвертей',
      (tester) async {
    final controller = await pumpRoundFive(tester);

    expect(paintOf(EarthView), isNot(circleOf(const Color(0xFF22C55E))));

    controller.put(
      ThreatType.escapeCapsule,
      controller.orbit.center - const Offset(0.253 + 0.021 + 0.002, 0),
    );
    await tester.pump(ms(50));

    expect(controller.health.quarters, 15);
    expect(controller.asteroids, isEmpty);
    expect(paintOf(EarthView), circleOf(const Color(0xFF22C55E)));
    expect(
      paintOf(CapsuleFxLayer),
      circleOf(CapsuleFxLayer.landingColor),
    );

    await tester.pump(ms(300));
  });

  testWidgets('AC2 экран: быстрый свайп снимает капсулу без урона',
      (tester) async {
    final controller = await pumpRoundFive(tester);
    final layer = find.byType(RoundTwoLayer);

    controller.put(ThreatType.escapeCapsule, const Offset(0.25, 0.25));
    await tester.pump();

    final g = await tester.createGesture(pointer: 1);
    await g.down(toScreen(tester, layer, const Offset(0.25, 0.25)),
        timeStamp: ms(0));
    await g.moveBy(const Offset(60, 0), timeStamp: ms(40));
    await g.up(timeStamp: ms(41));
    await tester.pump();

    expect(controller.asteroids, isEmpty);
    expect(controller.health.quarters, 14);
    expect(controller.health.events, isEmpty);
    expect(paintOf(CapsuleFxLayer), circleOf(CapsuleFxLayer.burstColor));
    expect(find.byKey(const Key('round-defeat-overlay')), findsNothing);
  });

  testWidgets('AC3 экран: контакт капсулы с астероидом — burst, 14 четвертей',
      (tester) async {
    final controller = await pumpRoundFive(tester);

    controller.put(ThreatType.asteroid, const Offset(0.25, 0.25));
    controller.put(ThreatType.escapeCapsule, const Offset(0.30, 0.25));
    await tester.pump(ms(50));

    expect(controller.asteroids, isEmpty);
    expect(controller.health.quarters, 14);
    expect(controller.health.events, isEmpty);
    expect(paintOf(CapsuleFxLayer), circleOf(CapsuleFxLayer.burstColor));
  });

  testWidgets('экран: ведение капсулы меняет траекторию и красит слой',
      (tester) async {
    final controller = await pumpRoundFive(tester);
    final layer = find.byType(RoundTwoLayer);

    controller.put(ThreatType.escapeCapsule, const Offset(0.25, 0.25));
    await tester.pump();

    final g = await tester.createGesture(pointer: 1);
    await g.down(toScreen(tester, layer, const Offset(0.25, 0.25)),
        timeStamp: ms(0));
    for (var i = 0; i < 3; i++) {
      await g.moveBy(const Offset(0, 14), timeStamp: ms((i + 1) * 50));
      await tester.pump(ms(50));
      final capsule = controller.asteroids
          .firstWhere((a) => a.type == ThreatType.escapeCapsule);
      expect(controller.isGuided(capsule), isTrue);
      expect(capsule.sim.velocity.dy, greaterThan(0));
    }
    expect(paintOf(RoundTwoLayer), circleOf(const Color(0xFF34D399)));
    await g.up(timeStamp: ms(200));
  });

  testWidgets('экран: капсула на поле красит RoundTwoLayer в 0xFF4ADE80',
      (tester) async {
    final controller = await pumpRoundFive(tester);
    controller.put(ThreatType.escapeCapsule, const Offset(0.25, 0.25));
    await tester.pump(ms(50));
    expect(paintOf(RoundTwoLayer), circleOf(const Color(0xFF4ADE80)));
  });

  testWidgets('переход G1App 4 → 5: RoundFiveScreen, здоровье общее',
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
    final controller4 = fourLayer.controller as RoundFourController;
    controller4.health.applyImpact(ImpactKind.fragment, const Offset(1, 0));
    final quartersBefore = controller4.health.quarters;
    controller4.roundElapsed = controller4.pacing.durationSec - 0.02;
    await pumpUntil(
      tester,
      () => find.byType(RoundFiveScreen).evaluate().isNotEmpty,
      maxFrames: 5,
    );

    expect(find.byType(RoundFiveScreen), findsOneWidget);
    expect(find.byType(RoundFourScreen), findsNothing);
    final fiveLayer =
        tester.widget<RoundTwoLayer>(find.byType(RoundTwoLayer));
    expect(fiveLayer.controller, isA<RoundFiveController>());
    expect(fiveLayer.controller.health, same(controller4.health));
    expect(fiveLayer.controller.health.quarters, quartersBefore);
    expect(quartersBefore, lessThan(20));
    expect(find.text('Спасательные капсулы'), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
  });

  testWidgets('RoundFourScreen без onVictory: оверлей победы на 59.98',
      (tester) async {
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
    await tester.pump();
    controller.roundElapsed = 59.98;
    await tester.pump(ms(50));
    expect(find.byKey(const Key('round-victory-overlay')), findsOneWidget);
  });
}
