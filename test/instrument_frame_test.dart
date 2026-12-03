/// Тесты рамки приборной панели (issue #34): игровое поле врезано в
/// рамку, свайп из зоны рамки у края экрана не доходит до игры, рамка
/// рисуется без ошибок на маленьком экране.
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:g1/game/health/planet_health.dart';
import 'package:g1/game/round1/round_one_controller.dart';
import 'package:g1/ui/asteroid_layer.dart';
import 'package:g1/ui/game_screen.dart';
import 'package:g1/ui/instrument_frame.dart';

/// Экран 800×600 → поле внутри рамки: (800−2fw)×(600−2fw).
Future<RoundOneController> pumpGame(
  WidgetTester tester, {
  Size size = const Size(800, 600),
  int seed = 3,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final controller = RoundOneController(
    health: PlanetHealth(),
    rng: math.Random(seed),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: GameScreen(health: controller.health, controller: controller),
    ),
  );
  return controller;
}

/// Ставит астероид у нижней кромки поля (в 30 px от неё) на курс
/// вправо: игроку нужен свайп у самого низа поля.
void placeNearBottomEdge(RoundOneController controller, double fieldHeight) {
  final sim = controller.sim;
  sim.position = Offset(
    0.5 * (800 - 2 * InstrumentFrame.frameWidth) / fieldHeight,
    (fieldHeight - 30) / fieldHeight,
  );
  sim.velocity = Offset(sim.targetSpeed, 0);
}

void main() {
  testWidgets('рамка приборной панели присутствует на экране', (tester) async {
    await pumpGame(tester);
    expect(find.byType(InstrumentFrame), findsOneWidget);
  });

  testWidgets('игровое поле врезано в рамку со всех сторон', (tester) async {
    await pumpGame(tester);
    const fw = InstrumentFrame.frameWidth;
    // Область рендера/жестов поля — экран минус рамка с каждой стороны.
    expect(
      tester.getSize(find.byType(AsteroidLayer)),
      const Size(800 - 2 * fw, 600 - 2 * fw),
    );
    expect(tester.getTopLeft(find.byType(AsteroidLayer)), const Offset(fw, fw));
  });

  testWidgets(
    'свайп из зоны рамки у нижнего края экрана не отбивает астероид',
    (tester) async {
      final controller = await pumpGame(tester);
      const fw = InstrumentFrame.frameWidth;
      const fieldH = 600 - 2 * fw;

      // Астероид — в 30 px от нижней кромки ПОЛЯ (это y=570 экрана).
      placeNearBottomEdge(controller, fieldH);

      // Свайп начинается в зоне рамки: в 10 px от нижнего края ЭКРАНА,
      // идёт вверх через астероид. Игрового жеста быть не должно.
      await tester.timedDragFrom(
        const Offset(400, 590),
        const Offset(0, -120),
        const Duration(milliseconds: 200),
      );
      expect(controller.deflections, 0);

      // Тот же свайп, начатый внутри поля по астероиду, — отбивает.
      placeNearBottomEdge(controller, fieldH);
      await tester.timedDragFrom(
        const Offset(400, 570),
        const Offset(0, -120),
        const Duration(milliseconds: 200),
      );
      expect(controller.deflections, 1);
    },
  );

  testWidgets('маленький экран 320×480: рамка рисуется без overflow', (
    tester,
  ) async {
    await pumpGame(tester, size: const Size(320, 480));
    expect(find.byType(InstrumentFrame), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
