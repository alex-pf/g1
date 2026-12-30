/// Виджет-тесты экрана раунда 3 «Появление Луны» (US-03, issue #6):
/// стартовая заставка выхода Луны на орбиту, гравитационное влияние
/// спутника на астероиды, уязвимость Луны (взрыв, −1 звезда, след
/// удара), мультитач-отбивание, рестарт после поражения и переходы
/// G1App между раундами.
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:g1/game/health/planet_health.dart';
import 'package:g1/game/pacing/round_pacing.dart';
import 'package:g1/game/round3/round_three_controller.dart';
import 'package:g1/main.dart';
import 'package:g1/ui/asteroid_layer.dart';
import 'package:g1/ui/game_screen.dart';
import 'package:g1/ui/moon_layer.dart';
import 'package:g1/ui/round_two_layer.dart';
import 'package:g1/ui/round_two_screen.dart';
import 'package:g1/ui/round_three_screen.dart';

/// Экран «планшет» 800×600 для раунда 3.
Future<RoundThreeController> pumpRoundThree(
  WidgetTester tester, {
  PlanetHealth? health,
}) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final controller = RoundThreeController(
    health: health ?? PlanetHealth(),
    rng: math.Random(5),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: RoundThreeScreen(health: controller.health, controller: controller),
    ),
  );
  return controller;
}

/// Позиция симуляции → глобальная позиция для тестового жеста.
Offset toScreen(WidgetTester tester, Finder layer, Offset fieldPosition) {
  return tester.getTopLeft(layer) +
      fieldPosition * tester.getSize(layer).height;
}

/// Пампит кадры по 50 мс (экран ограничивает шаг 0.05 с), пока
/// заставка не закончится, но не более 120 кадров.
Future<void> finishIntro(WidgetTester tester, RoundThreeController controller) async {
  var guard = 0;
  while (controller.isIntro && guard++ < 120) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(controller.isIntro, isFalse);
}

/// Второй астероид ставится в (0.15, 0.85) курсом влево.
void parkSecond(RoundThreeController controller) {
  final sim = controller.asteroids[1].sim;
  sim.position = const Offset(0.15, 0.85);
  sim.velocity = Offset(-sim.targetSpeed, 0);
}

/// Первый астероид направлен в Луну: позиция рядом со спутником,
/// скорость вниз — гарантированное попадание.
Future<void> hitMoon(WidgetTester tester, RoundThreeController controller) async {
  parkSecond(controller);
  final sim = controller.asteroids.first.sim;
  sim.position = controller.moonPosition + const Offset(0.05, 0);
  sim.velocity = Offset(0, sim.targetSpeed);
  await tester.pump(const Duration(milliseconds: 50));
}

/// Пампит кадры, пока не выполнится условие (или выйдет лимит).
Future<void> pumpUntil(WidgetTester tester, bool Function() done, {int maxFrames = 100}) async {
  for (var i = 0; i < maxFrames && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets(
    'заставка появления Луны: слой, таймер и текст, движущаяся Луна, '
    'касание не отбивает; после заставки таймер идёт (AC1)',
    (tester) async {
      final controller = await pumpRoundThree(tester);

      // 10 кадров заставки: слой Луны, таймер и текст на месте.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(MoonLayer), findsOneWidget);
      expect(find.text('0:55'), findsOneWidget);
      expect(find.text('Появление Луны'), findsOneWidget);

      // Луна движется между кадрами заставки.
      final layer = find.byType(MoonLayer);
      final posA = tester
          .widget<MoonLayer>(layer)
          .controller
          .moonPosition;
      await tester.pump(const Duration(milliseconds: 50));
      final posB = tester
          .widget<MoonLayer>(layer)
          .controller
          .moonPosition;
      expect(posB, isNot(equals(posA)));

      // Во время заставки отбивание недоступно: касание рядом с первым
      // астероидом (смещение 5 px) не даёт ни одного отбоя.
      final sim = controller.asteroids.first.sim;
      sim.position = const Offset(0.3, 0.5);
      await tester.tapAt(
        toScreen(tester, find.byType(RoundTwoLayer), sim.position) +
            const Offset(5, 0),
      );
      expect(controller.deflections, 0);

      await finishIntro(tester, controller);

      // Ещё 25 кадров с астероидом на безопасном курсе: таймер уходит
      // с 55 секунд, текст '0:55' исчезает.
      parkSecond(controller);
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(controller.remainingSec, lessThan(55));
      expect(find.text('0:55'), findsNothing);
    },
  );

  testWidgets(
    'уязвимость Луны: до удара кратер не рисуется, после — взрыв, '
    '−1 звезда и след удара держится (AC3)',
    (tester) async {
      final controller = await pumpRoundThree(tester);
      await finishIntro(tester, controller);

      final craterMatcher = paints
        ..something((method, args) =>
            method == #drawCircle &&
            (args[2] as Paint).color.toARGB32() == MoonLayer.craterColor.toARGB32());
      final moonPaint = find.descendant(of: find.byType(MoonLayer), matching: find.byType(CustomPaint));

      // До удара слой Луны не рисует ни одного кратера.
      expect(moonPaint, isNot(craterMatcher));

      await hitMoon(tester, controller);

      // После попадания: 16 четвертей (−1 звезда) и один активный взрыв.
      expect(controller.health.quarters, 16);
      expect(controller.explosions, hasLength(1));

      // Кратер теперь рисуется на поверхности Луны.
      expect(moonPaint, craterMatcher);

      // 12 кадров: астероиды в безопасных точках, взрыв догорает,
      // а след удара остаётся.
      const spots = <Offset>[Offset(0.15, 0.15), Offset(0.15, 0.85)];
      for (var i = 0; i < 12; i++) {
        for (var k = 0; k < controller.asteroids.length; k++) {
          controller.asteroids[k].sim.position = spots[k % spots.length];
        }
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(controller.explosions, isEmpty);
      expect(moonPaint, craterMatcher);
      expect(controller.health.quarters, 16);
    },
  );

  testWidgets('мультитач: два пальца отбивают два астероида (US-03)',
      (tester) async {
    final controller = await pumpRoundThree(tester);
    await finishIntro(tester, controller);

    controller.asteroids[0].sim.position = const Offset(0.3, 0.2);
    controller.asteroids[1].sim.position = const Offset(1.1, 0.85);

    final layer = find.byType(RoundTwoLayer);
    final finger1 = await tester.startGesture(
      toScreen(tester, layer, const Offset(0.3, 0.2)),
      pointer: 1,
    );
    final finger2 = await tester.startGesture(
      toScreen(tester, layer, const Offset(1.1, 0.85)),
      pointer: 2,
    );
    await finger1.moveBy(const Offset(0, -80));
    await finger2.moveBy(const Offset(0, 80));
    await tester.pump();

    expect(controller.deflections, 2);

    await finger1.up();
    await finger2.up();
  });

  testWidgets('рестарт после поражения: оверлей уходит, заставка заново',
      (tester) async {
    final controller = await pumpRoundThree(
      tester,
      health: PlanetHealth(initialQuarters: 4),
    );
    await finishIntro(tester, controller);
    await hitMoon(tester, controller);
    await tester.pump();

    expect(find.byKey(const Key('round-defeat-overlay')), findsOneWidget);

    await tester.tap(find.byKey(const Key('round-restart-button')));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('round-defeat-overlay')), findsNothing);
    expect(controller.health.quarters, 20);
    expect(controller.health.events, isEmpty);
    expect(controller.isIntro, isTrue);
    expect(find.text('0:55'), findsOneWidget);
  });

  testWidgets('RoundTwoScreen.onVictory вызывается один раз', (tester) async {
    final pacing = RoundPacing(
      roundNumber: 2,
      name: 'Проверка победы',
      durationSec: 2,
      initialThreats: const {},
      maxObjectsOnScreen: 4,
      speedGrowth: const LinearSpeedGrowth(toPercent: 0, durationSec: 2),
    );
    var victoryCount = 0;
    final controller = RoundTwoController(
      health: PlanetHealth(),
      pacing: pacing,
      rng: math.Random(5),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RoundTwoScreen(
          health: controller.health,
          controller: controller,
          onVictory: () => victoryCount++,
        ),
      ),
    );

    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(victoryCount, 1);
  });

  testWidgets('переходы G1App: 1 → 2 → 3, здоровье общее, заставка заново',
      (tester) async {
    await tester.pumpWidget(const G1App());

    // Первый раунд: доводим таймер до конца без 45 секунд анимации.
    final first = tester.widget<AsteroidLayer>(find.byType(AsteroidLayer));
    final controller1 = first.controller;
    controller1.roundElapsed = controller1.pacing.durationSec - 0.02;
    await pumpUntil(
      tester,
      () => find.byType(RoundTwoScreen).evaluate().isNotEmpty,
      maxFrames: 5,
    );
    expect(find.byType(RoundTwoScreen), findsOneWidget);
    expect(find.byType(RoundThreeScreen), findsNothing);

    // Второй раунд: то же самое до перехода в третий.
    final second = tester.widget<RoundTwoLayer>(find.byType(RoundTwoLayer));
    final controller2 = second.controller;
    controller2.roundElapsed = controller2.pacing.durationSec - 0.02;
    await pumpUntil(
      tester,
      () => find.byType(RoundThreeScreen).evaluate().isNotEmpty,
      maxFrames: 5,
    );
    expect(find.byType(RoundThreeScreen), findsOneWidget);
    expect(find.byType(GameScreen), findsNothing);

    // Контроллер нового слоя — RoundThreeController с тем же здоровьем,
    // заставка идёт заново, таймер показывает 55 секунд.
    final third = tester.widget<RoundTwoLayer>(find.byType(RoundTwoLayer));
    expect(third.controller, isA<RoundThreeController>());
    final roundThree = third.controller as RoundThreeController;
    expect(roundThree.health, same(controller2.health));
    expect(roundThree.isIntro, isTrue);
    expect(find.text('0:55'), findsOneWidget);
  });
}
