/// Виджет-тесты экранов раундов (US-01, issue #4; US-02, issue #5):
/// smoke, жест отбивания, мультитач двумя пальцами, поражение после
/// 5 попаданий с рестартом, победа по таймеру.
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:g1/game/health/planet_health.dart';
import 'package:g1/game/pacing/round_pacing.dart';
import 'package:g1/game/round1/round_one_controller.dart';
import 'package:g1/game/round2/round_two_controller.dart';
import 'package:g1/main.dart';
import 'package:g1/ui/asteroid_layer.dart';
import 'package:g1/ui/earth_view.dart';
import 'package:g1/ui/game_screen.dart';
import 'package:g1/ui/instrument_frame.dart';
import 'package:g1/ui/lives_indicator.dart';
import 'package:g1/ui/round_two_layer.dart';
import 'package:g1/ui/round_two_screen.dart';

/// Экран «планшет» 800×600, игровое поле находится внутри рамки.
Future<RoundOneController> pumpGame(
  WidgetTester tester, {
  PlanetHealth? health,
  RoundPacing? pacing,
  int seed = 3,
}) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final controller = RoundOneController(
    health: health ?? PlanetHealth(),
    pacing: pacing,
    rng: math.Random(seed),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: GameScreen(health: controller.health, controller: controller),
    ),
  );
  return controller;
}

/// Ставит астероид на гарантированный курс в Землю с близкой дистанции.
void aimAtEarth(RoundOneController controller) {
  final sim = controller.sim;
  sim.position = Offset(sim.earthCenter.dx - 0.3, sim.earthCenter.dy);
  sim.velocity = Offset(sim.targetSpeed, 0);
}

/// Позиция симуляции → глобальная позиция для тестового жеста.
Offset toScreen(WidgetTester tester, Finder layer, Offset fieldPosition) {
  return tester.getTopLeft(layer) +
      fieldPosition * tester.getSize(layer).height;
}

Future<RoundTwoController> pumpRoundTwo(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final controller = RoundTwoController(
    health: PlanetHealth(),
    rng: math.Random(5),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: RoundTwoScreen(health: controller.health, controller: controller),
    ),
  );
  return controller;
}

/// Пампит кадры, пока не выполнится условие (или выйдет лимит).
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  int maxFrames = 100,
}) async {
  for (var i = 0; i < maxFrames && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('игра стартует с одного астероида в первом раунде', (
    tester,
  ) async {
    await tester.pumpWidget(const G1App());

    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.byType(InstrumentFrame), findsOneWidget);
    expect(find.byType(LivesIndicator), findsOneWidget);
    expect(find.byType(EarthView), findsOneWidget);
    final first = tester.widget<AsteroidLayer>(find.byType(AsteroidLayer));
    expect(first.controller.isAttached, isTrue);
    expect(find.byType(RoundTwoLayer), findsNothing);
    for (var i = 0; i < PlanetHealth.maxStars; i++) {
      expect(find.byKey(Key('lives-star-$i')), findsOneWidget);
    }
    expect(find.byKey(const Key('round-timer')), findsOneWidget);
    expect(find.text('0:45'), findsOneWidget);
  });

  testWidgets(
    'после победы в первом раунде стартует второй с двумя астероидами',
    (tester) async {
      await tester.pumpWidget(const G1App());

      final first = tester.widget<AsteroidLayer>(find.byType(AsteroidLayer));
      final controller = first.controller;
      aimAtEarth(controller);
      await pumpUntil(tester, () => controller.impacts == 1);
      final remainingHealth = controller.health.quarters;
      expect(remainingHealth, lessThan(PlanetHealth.maxQuarters));
      expect(find.byType(RoundTwoScreen), findsNothing);

      // Доводим реальный тикер до конца таймера без 45 секунд анимации.
      controller.roundElapsed = controller.pacing.durationSec - 0.02;
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(GameScreen), findsNothing);
      final second = tester.widget<RoundTwoLayer>(find.byType(RoundTwoLayer));
      expect(second.controller.asteroids, hasLength(2));
      expect(second.controller.health, same(controller.health));
      expect(second.controller.health.quarters, remainingHealth);
      expect(find.text('0:50'), findsOneWidget);
    },
  );

  testWidgets('поражение в первом раунде не открывает второй', (tester) async {
    await tester.pumpWidget(const G1App());

    final first = tester.widget<AsteroidLayer>(find.byType(AsteroidLayer));
    final controller = first.controller;
    for (var hit = 0; hit < 5; hit++) {
      aimAtEarth(controller);
      await pumpUntil(tester, () => controller.impacts == hit + 1);
    }

    expect(find.byKey(const Key('round-defeat-overlay')), findsOneWidget);
    expect(find.byType(RoundTwoScreen), findsNothing);
  });

  testWidgets('игра ждёт появления поля для первого раунда', (tester) async {
    tester.view.physicalSize = const Size(40, 40);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const G1App());

    expect(tester.takeException(), isNull);
    expect(find.byType(AsteroidLayer), findsNothing);

    tester.view.physicalSize = const Size(800, 600);
    await tester.pump();
    final first = tester.widget<AsteroidLayer>(find.byType(AsteroidLayer));
    expect(first.controller.isAttached, isTrue);
    expect(first.controller.sim.position.isFinite, isTrue);
  });

  testWidgets('раунд 2 ждёт появления поля внутри рамки', (tester) async {
    tester.view.physicalSize = const Size(40, 40);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final controller = RoundTwoController(health: PlanetHealth());
    await tester.pumpWidget(
      MaterialApp(
        home: RoundTwoScreen(health: controller.health, controller: controller),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(controller.isAttached, isFalse);

    tester.view.physicalSize = const Size(800, 600);
    await tester.pump();
    expect(controller.isAttached, isTrue);
    expect(controller.asteroids, hasLength(2));
  });

  testWidgets('мультитач: два пальца отбивают два астероида (US-02, критерий 1)',
      (tester) async {
    final controller = await pumpRoundTwo(tester);

    // Два астероида в известных точках игрового поля.
    final first = controller.asteroids[0].sim;
    final second = controller.asteroids[1].sim;
    first.position = const Offset(0.3, 0.5);
    first.velocity = Offset(first.targetSpeed, 0);
    second.position = const Offset(1.1, 0.5);
    second.velocity = Offset(second.targetSpeed, 0);

    // Два одновременных касания: палец 1 свайпает вверх, палец 2 — вниз.
    final layer = find.byType(RoundTwoLayer);
    final finger1 = await tester.startGesture(
      toScreen(tester, layer, first.position),
      pointer: 1,
    );
    final finger2 = await tester.startGesture(
      toScreen(tester, layer, second.position),
      pointer: 2,
    );
    await finger1.moveBy(const Offset(0, -80));
    await finger2.moveBy(const Offset(0, 80));
    await tester.pump();

    expect(controller.deflections, 2);
    expect(first.velocity.dy, lessThan(0)); // первый полетел вверх
    expect(second.velocity.dy, greaterThan(0)); // второй — вниз

    await finger1.up();
    await finger2.up();
  });

  testWidgets('касание в раунде 2: рамка не принимает игровые жесты', (
    tester,
  ) async {
    final controller = await pumpRoundTwo(tester);
    final asteroid = controller.asteroids.first.sim;
    asteroid.position = const Offset(0.7, 0.98);
    asteroid.velocity = Offset(asteroid.targetSpeed, 0);
    controller.asteroids.last.sim.position = const Offset(0.2, 0.2);
    final center = toScreen(tester, find.byType(RoundTwoLayer), asteroid.position);

    // Рядом с астероидом, но за нижней границей поля.
    final edge = await tester.startGesture(Offset(center.dx, 582));
    await edge.moveTo(center);
    await edge.up();
    expect(controller.deflections, 0);

    // Касание ниже центра, но внутри поля, отбивает астероид вверх.
    await tester.tapAt(center + const Offset(0, 5));
    expect(controller.deflections, 1);
    expect(asteroid.velocity.dy, lessThan(0));
  });

  testWidgets('отмена касания в раунде 2 не отбивает астероид', (tester) async {
    final controller = await pumpRoundTwo(tester);
    final asteroid = controller.asteroids.first.sim;
    asteroid.position = const Offset(0.3, 0.5);
    final center = toScreen(tester, find.byType(RoundTwoLayer), asteroid.position);
    final gesture = await tester.startGesture(center + const Offset(5, 0));
    await gesture.cancel();
    expect(controller.deflections, 0);
  });

  testWidgets('экран раунда 1: свайп по астероиду меняет его направление '
      '(критерий 2)', (tester) async {
    final controller = await pumpGame(tester);
    final sim = controller.sim;
    // Известная позиция внутри игрового поля.
    sim.position = const Offset(0.3, 0.5);
    sim.velocity = Offset(sim.targetSpeed, 0);
    final before = sim.velocity;

    await tester.timedDragFrom(
      toScreen(tester, find.byType(AsteroidLayer), sim.position),
      const Offset(0, -120),
      const Duration(milliseconds: 200),
    );

    expect(controller.deflections, 1);
    expect(sim.velocity.dy, lessThan(0)); // полетел вверх за пальцем
    // Курс — почти вертикально вверх (гравитация за кадры драга
    // слегка догибает вектор, поэтому не строгий ноль по dx).
    expect(sim.velocity.dx.abs(),
        lessThan(sim.velocity.distance * 0.25));
    expect(sim.velocity.distance, closeTo(before.distance, 1e-3));
  });

  testWidgets('5 попаданий → осколки и оверлей поражения, рестарт (критерий 3)',
      (tester) async {
    final controller = await pumpGame(tester);
    final health = controller.health;

    for (var hit = 0; hit < 5; hit++) {
      aimAtEarth(controller);
      await pumpUntil(tester, () => controller.impacts == hit + 1);
    }

    expect(health.quarters, 0);
    expect(controller.state, RoundState.defeat);
    expect(health.stage, EarthStage.debris);
    expect(find.byKey(const Key('round-defeat-overlay')), findsOneWidget);
    expect(find.text('Поражение'), findsOneWidget);

    // Рестарт: шкала и таймер сброшены, раунд идёт заново.
    await tester.tap(find.byKey(const Key('round-restart-button')));
    // Даём отработать отложенным эффектам индикатора жизней
    // (лечебная вспышка планируется с задержкой 250 мс).
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.state, RoundState.playing);
    expect(health.quarters, PlanetHealth.maxQuarters);
    expect(find.byKey(const Key('round-defeat-overlay')), findsNothing);
    expect(find.text('0:45'), findsOneWidget);
  });

  testWidgets('истёкший таймер с живой планетой → оверлей победы',
      (tester) async {
    const pacing = RoundPacing(
      roundNumber: 1,
      name: 'Базовая защита',
      durationSec: 2,
      initialThreats: {},
      maxObjectsOnScreen: 1,
      speedGrowth: LinearSpeedGrowth(toPercent: 0, durationSec: 2),
    );
    final controller = await pumpGame(tester, pacing: pacing);

    // Держим астероид на безопасной дистанции до конца таймера.
    var guard = 0;
    while (controller.state == RoundState.playing && guard++ < 60) {
      final sim = controller.sim;
      sim.position = const Offset(0.1, 0.1);
      sim.velocity = Offset(sim.targetSpeed, 0);
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(controller.state, RoundState.victory);
    expect(find.byKey(const Key('round-victory-overlay')), findsOneWidget);
    expect(find.text('Раунд пройден!'), findsOneWidget);
    expect(controller.health.quarters, PlanetHealth.maxQuarters);
  });
}
