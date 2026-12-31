import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../game/round5/round_five_controller.dart';
import 'lives_indicator.dart';

/// Слой визуальных эффектов капсулы раунда 5: посадка на Землю
/// и снятие капсулы с поля в космосе.
class CapsuleFxLayer extends StatelessWidget {
  const CapsuleFxLayer({super.key, required this.controller});

  final RoundFiveController controller;

  static const Color landingColor = Color(0xFF34D399);
  static const Color goldColor = Color(0xFFFFD75E);
  static const Color burstColor = Color(0xFFFF5A2E);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _CapsuleFxPainter(controller, MediaQuery.paddingOf(context)),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _CapsuleFxPainter extends CustomPainter {
  _CapsuleFxPainter(this.controller, this.padding) : super(repaint: controller);

  final RoundFiveController controller;
  final EdgeInsets padding;

  @override
  bool shouldRepaint(covariant _CapsuleFxPainter oldDelegate) => true;

  @override
  void paint(Canvas canvas, Size size) {
    if (!controller.isAttached) return;
    final unit = size.height;
    for (final effect in controller.capsuleEffects) {
      final center = effect.position * unit;
      if (effect.kind == CapsuleEffectKind.landed) {
        _paintLanded(canvas, effect, center, unit);
      } else {
        _paintRemoved(canvas, effect, center, unit);
      }
    }
  }

  void _paintLanded(Canvas canvas, CapsuleEffect effect, Offset center, double unit) {
    final t = effect.progress;
    final fade = 1 - t;

    canvas.drawCircle(
      center,
      unit * 0.05,
      Paint()
        ..color = CapsuleFxLayer.landingColor.withValues(alpha: 0.4 * fade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    canvas.drawCircle(
      center,
      unit * (0.03 + 0.10 * t),
      Paint()
        ..color = CapsuleFxLayer.landingColor.withValues(alpha: 0.9 * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4 * fade + 1
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    canvas.drawCircle(
      center,
      unit * (0.02 + 0.07 * t),
      Paint()
        ..color = CapsuleFxLayer.goldColor.withValues(alpha: 0.8 * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * fade + 0.5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    if (effect.healedQuarters > 0 && effect.age < 0.5) {
      final star = ((controller.health.quarters - 1) ~/ 4).clamp(0, 4);
      final inset = LivesIndicator.safeZonePadding + LivesIndicator.starSize / 2;
      final target = Offset(
        padding.left + inset + star * (LivesIndicator.starSize + LivesIndicator.starSpacing),
        padding.top + inset,
      );
      final p = effect.age / 0.5;
      final s = p * p * (3 - 2 * p);
      final head = Offset.lerp(center, target, s)!;
      final tail = Offset.lerp(center, target, math.max(0.0, s - 0.12))!;

      canvas.drawLine(
        tail,
        head,
        Paint()
          ..color = CapsuleFxLayer.goldColor.withValues(alpha: 0.6)
          ..strokeWidth = 3,
      );

      canvas.drawCircle(
        head,
        12,
        Paint()
          ..color = CapsuleFxLayer.landingColor.withValues(alpha: 0.6)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );

      canvas.drawCircle(
        head,
        5,
        Paint()..color = CapsuleFxLayer.goldColor.withValues(alpha: 0.6),
      );
    }
  }

  void _paintRemoved(Canvas canvas, CapsuleEffect effect, Offset center, double unit) {
    final t = effect.progress;
    final fade = 1 - t;

    if (effect.age < 0.15) {
      final f = 1 - effect.age / 0.15;
      canvas.drawCircle(
        center,
        unit * 0.05,
        Paint()
          ..color = CapsuleFxLayer.burstColor.withValues(alpha: 0.9 * f)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(
        center,
        unit * 0.025,
        Paint()..color = const Color(0xFFFFB347).withValues(alpha: 0.9 * f),
      );
    }

    for (var i = 0; i < 10; i++) {
      final a = i * 2 * math.pi / 10 + 0.2;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        center + dir * unit * (0.015 + 0.05 * t),
        center + dir * unit * (0.025 + 0.07 * t),
        Paint()
          ..color = const Color(0xFFFFB347).withValues(alpha: 0.9 * fade)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
  }
}
