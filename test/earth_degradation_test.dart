/// Виджет-тесты плавной деградации Земли (US-04, issue #8, критерий AC3):
/// первые признаки высыхания после попадания одного мелкого осколка
/// в Землю или Луну — индикатор жизни уменьшается ровно на 1/4 звезды,
/// а цвет океанов и материков на диске Земли меняется без скачков.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:g1/game/health/impact_kind.dart';
import 'package:g1/game/health/planet_health.dart';
import 'package:g1/ui/earth_view.dart';

/// Хелпер 1: тип результата именно Object — PaintPattern не является
/// подтипом Matcher, поэтому с типом Matcher файл не скомпилируется.
Object landPaint(Color color) => paints
  ..something((method, args) =>
      method == #drawCircle &&
      (args[2] as Paint).color.toARGB32() == color.toARGB32());

/// Хелпер 2: применяет удар [hit] и проверяет, что цвет суши на Земле
/// сменился с цвета 20 четвертей на цвет 19 четвертей без скачка.
Future<void> checkDrying(WidgetTester tester, void Function(PlanetHealth health) hit) async {
  final health = PlanetHealth();
  addTearDown(health.dispose);
  await tester.pumpWidget(MaterialApp(
    home: Center(
      child: SizedBox(
        width: 300,
        height: 300,
        child: EarthView(health: health),
      ),
    ),
  ));
  final earth = find.descendant(
    of: find.byType(EarthView),
    matching: find.byType(CustomPaint),
  );
  final before = earthLandColor(PlanetHealth(initialQuarters: 20));
  final after = earthLandColor(PlanetHealth(initialQuarters: 19));
  expect(earth, landPaint(before));
  expect(earth, isNot(landPaint(after)));
  hit(health);
  await tester.pump(const Duration(milliseconds: 50));
  expect(health.quarters, 19);
  expect(earth, landPaint(after));
  expect(earth, isNot(landPaint(before)));
}

void main() {
  test('базовые цвета меняются по четвертям без скачков', () {
    for (var q = 20; q >= 2; q--) {
      final a = earthBaseColors(PlanetHealth(initialQuarters: q));
      final b = earthBaseColors(PlanetHealth(initialQuarters: q - 1));
      for (final pair in <(Color, Color)>[(a.light, b.light), (a.dark, b.dark)]) {
        final (x, y) = pair;
        expect((x.r - y.r).abs(), lessThan(0.17), reason: 'четверти $q → ${q - 1}');
        expect((x.g - y.g).abs(), lessThan(0.17), reason: 'четверти $q → ${q - 1}');
        expect((x.b - y.b).abs(), lessThan(0.17), reason: 'четверти $q → ${q - 1}');
      }
    }
  });

  test('первая потерянная четверть меняет океаны и сушу', () {
    final colors20 = earthBaseColors(PlanetHealth(initialQuarters: 20));
    final colors19 = earthBaseColors(PlanetHealth(initialQuarters: 19));
    expect(colors19.light, isNot(equals(colors20.light)));
    expect(colors19.dark, isNot(equals(colors20.dark)));
    expect(
      earthLandColor(PlanetHealth(initialQuarters: 19)),
      isNot(equals(earthLandColor(PlanetHealth(initialQuarters: 20)))),
    );
  });

  testWidgets('осколок в Землю: на Земле видно высыхание', (tester) async {
    await checkDrying(
      tester,
      (h) => h.applyImpact(ImpactKind.fragment, const Offset(0.3, -0.2)),
    );
  });

  testWidgets('осколок в Луну: на Земле видно высыхание', (tester) async {
    await checkDrying(
      tester,
      (h) => h.applyMoonImpact(ImpactKind.fragment, const Offset(0.3, -0.2)),
    );
  });
}
