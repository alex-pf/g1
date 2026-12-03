/// Рамка приборной панели (issue #34): врезает игровое поле в bezel,
/// чтобы игровой свайп не начинался от самого края экрана.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Рамка «приборной панели» вокруг игрового поля (issue #34).
///
/// Проблема: свайп по астероиду у нижнего края экрана начинался от самого
/// края, и жест перехватывался ОС (сворачивание приложения). Рамка врезает
/// поле внутрь: астероид никогда не оказывается ближе [frameWidth] к краю,
/// и игроку не нужно начинать жест с края экрана. Зона рамки игровых
/// жестов не порождает: область жестов (GestureDetector экрана) врезана
/// внутрь рамки вместе с полем.
///
/// Ширина [frameWidth] = 28 pt выбрана разработчиком: это ≥ 18 pt
/// «краевого буфера хвата» из docs/hitboxes.md §3 (вся буферная зона
/// оказывается внутри рамки), при этом bezel остаётся тонким — потеря
/// поля ~9 % высоты на телефоне.
class InstrumentFrame extends StatelessWidget {
  const InstrumentFrame({super.key, required this.child});

  /// Игровое поле, врезаемое в рамку.
  final Widget child;

  /// Ширина рамки в логических px (обоснование — в доке класса).
  static const double frameWidth = 28;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        // Поле, врезанное в рамку: жесты и рендер — только внутри неё.
        Padding(padding: const EdgeInsets.all(frameWidth), child: child),
        // Декоративный bezel поверх фона и кромки поля; касания
        // пропускает насквозь — в зоне рамки жестов нет вовсе.
        const Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: InstrumentFramePainter()),
          ),
        ),
      ],
    );
  }
}

/// Отрисовка рамки приборной панели: тёмный металл по периметру,
/// светящаяся внутренняя кромка, крепёж и швы панелей. Без анимаций —
/// перерисовка только при смене размера.
class InstrumentFramePainter extends CustomPainter {
  const InstrumentFramePainter();

  static const Color _metalOuter = Color(0xFF10141C);
  static const Color _metalMid = Color(0xFF242C3A);
  static const Color _metalInner = Color(0xFF3D4A5E);
  static const Color _accent = Color(0xFF59D8E6);
  static const Color _seam = Color(0xFF0B0E14);

  @override
  void paint(Canvas canvas, Size size) {
    // На крошечных экранах рамку сжимаем, чтобы не уйти в минус.
    final w = math.min(
      InstrumentFrame.frameWidth,
      math.min(size.width, size.height) / 2,
    );
    if (w <= 0) return;
    final rect = Offset.zero & size;

    _paintMetalStrips(canvas, rect, w);
    _paintSeams(canvas, rect, w);
    if (w >= 12) _paintBolts(canvas, rect, w);
    _paintInnerEdge(canvas, rect, w);
  }

  /// Металлические полосы по периметру: градиент поперёк толщины —
  /// тёмный у края экрана, светлая кромка у игрового поля.
  void _paintMetalStrips(Canvas canvas, Rect rect, double w) {
    Paint strip(Rect r, AlignmentGeometry begin, AlignmentGeometry end) {
      return Paint()
        ..shader = LinearGradient(
          begin: begin,
          end: end,
          colors: const <Color>[_metalOuter, _metalMid, _metalInner],
          stops: const <double>[0, 0.55, 1],
        ).createShader(r);
    }

    // Верх/низ — на всю ширину, бока — между ними (без двойной заливки).
    final top = Rect.fromLTWH(rect.left, rect.top, rect.width, w);
    final bottom = Rect.fromLTWH(rect.left, rect.bottom - w, rect.width, w);
    final left = Rect.fromLTWH(rect.left, rect.top + w, w, rect.height - 2 * w);
    final right = Rect.fromLTWH(
      rect.right - w,
      rect.top + w,
      w,
      rect.height - 2 * w,
    );

    canvas
      ..drawRect(top, strip(top, Alignment.topCenter, Alignment.bottomCenter))
      ..drawRect(
        bottom,
        strip(bottom, Alignment.bottomCenter, Alignment.topCenter),
      )
      ..drawRect(left, strip(left, Alignment.centerLeft, Alignment.centerRight))
      ..drawRect(
        right,
        strip(right, Alignment.centerRight, Alignment.centerLeft),
      );

    // Тонкая тёмная кромка по самому краю экрана.
    canvas.drawRect(
      rect.deflate(0.5),
      Paint()
        ..color = _seam
        ..style = PaintingStyle.stroke,
    );
  }

  /// Швы панелей: врезные риски поперёк полос, делящие bezel на сегменты.
  void _paintSeams(Canvas canvas, Rect rect, double w) {
    final paint = Paint()
      ..color = _seam.withValues(alpha: 0.85)
      ..strokeWidth = 1;
    final highlight = Paint()
      ..color = Colors.white.withValues(alpha: 0.09)
      ..strokeWidth = 1;
    for (final t in <double>[1 / 3, 2 / 3]) {
      // Верх и низ: вертикальные риски.
      final x = rect.left + rect.width * t;
      canvas
        ..drawLine(Offset(x, rect.top + 2), Offset(x, rect.top + w - 2), paint)
        ..drawLine(
          Offset(x + 1, rect.top + 2),
          Offset(x + 1, rect.top + w - 2),
          highlight,
        )
        ..drawLine(
          Offset(x, rect.bottom - w + 2),
          Offset(x, rect.bottom - 2),
          paint,
        )
        ..drawLine(
          Offset(x + 1, rect.bottom - w + 2),
          Offset(x + 1, rect.bottom - 2),
          highlight,
        );
      // Бока: горизонтальные риски.
      final y = rect.top + rect.height * t;
      canvas
        ..drawLine(
          Offset(rect.left + 2, y),
          Offset(rect.left + w - 2, y),
          paint,
        )
        ..drawLine(
          Offset(rect.left + 2, y + 1),
          Offset(rect.left + w - 2, y + 1),
          highlight,
        )
        ..drawLine(
          Offset(rect.right - w + 2, y),
          Offset(rect.right - 2, y),
          paint,
        )
        ..drawLine(
          Offset(rect.right - w + 2, y + 1),
          Offset(rect.right - 2, y + 1),
          highlight,
        );
    }
  }

  /// Крепёж: болты по углам и (на длинных сторонах) в середине полос.
  void _paintBolts(Canvas canvas, Rect rect, double w) {
    final r = math.min(w * 0.18, 5.0);
    final half = w / 2;
    final centers = <Offset>[
      Offset(rect.left + half, rect.top + half),
      Offset(rect.right - half, rect.top + half),
      Offset(rect.left + half, rect.bottom - half),
      Offset(rect.right - half, rect.bottom - half),
    ];
    if (rect.width > 480) {
      centers
        ..add(Offset(rect.center.dx, rect.top + half))
        ..add(Offset(rect.center.dx, rect.bottom - half));
    }
    if (rect.height > 480) {
      centers
        ..add(Offset(rect.left + half, rect.center.dy))
        ..add(Offset(rect.right - half, rect.center.dy));
    }
    for (final c in centers) {
      _paintBolt(canvas, c, r);
    }
  }

  /// Один болт: тень, стальной диск с бликом, шлиц.
  void _paintBolt(Canvas canvas, Offset center, double r) {
    canvas.drawCircle(
      center + const Offset(0, 1),
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.5, -0.5),
          colors: const <Color>[Color(0xFF93A1B4), Color(0xFF39424F)],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = _seam
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final slot = Offset(r * 0.55, r * 0.55);
    canvas.drawLine(
      center - slot,
      center + slot,
      Paint()
        ..color = _seam
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Внутренняя кромка у поля: светящаяся акцентная линия и мягкая
  /// тень, «утапливающая» экран в панель.
  void _paintInnerEdge(Canvas canvas, Rect rect, double w) {
    final boundary = rect.deflate(w);
    // Тень по кромке поля (заходит и на bezel, и на поле).
    canvas.drawRect(
      boundary,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    // Свечение и акцентная линия со стороны рамки.
    final line = rect.deflate(w - 1.5);
    canvas
      ..drawRect(
        line,
        Paint()
          ..color = _accent.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      )
      ..drawRect(
        line,
        Paint()
          ..color = _accent.withValues(alpha: 0.95)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
  }

  @override
  bool shouldRepaint(InstrumentFramePainter oldDelegate) => false;
}
