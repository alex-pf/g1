/// Экран раунда 5 «Спасательные капсулы» (US-05, issue #9).
///
/// Тонкая обёртка над [RoundTwoScreen]: весь игровой контур — тикер,
/// HUD (жизни и таймер в безопасных зонах), мультитач-отбивание астероидов
/// и оверлеи победы/поражения — делает сам [RoundTwoScreen]. Этот экран
/// только передаёт контроллер раунда 5 ([RoundFiveController]) и слои
/// Луны и эффектов капсулы ([MoonLayer], [CapsuleFxLayer]).
///
/// Капсулу можно мягко вести пальцем, посадка на Землю восстанавливает
/// 1/4 звезды.
///
/// Своего тикера, HUD и обработки касаний здесь нет: всё это делает
/// RoundTwoScreen.
library;

import 'package:material_ui/material_ui.dart';

import '../game/health/planet_health.dart';
import '../game/round5/round_five_controller.dart';
import 'capsule_fx_layer.dart';
import 'moon_layer.dart';
import 'round_two_screen.dart';

/// Экран раунда 5: спасательная капсула на орбите, мягкое ведение её
/// пальцем и восстановление 1/4 звезды при посадке на Землю.
class RoundFiveScreen extends StatefulWidget {
  const RoundFiveScreen({super.key, required this.health, this.controller, this.onVictory});

  final PlanetHealth health;

  /// Контроллер раунда 5; если не передан, создаётся внутри экрана
  /// (и тогда же освобождается). В тестах передаётся снаружи.
  final RoundFiveController? controller;

  /// Вызывается один раз при переходе из игры в победу.
  final VoidCallback? onVictory;

  @override
  State<RoundFiveScreen> createState() => _RoundFiveScreenState();
}

class _RoundFiveScreenState extends State<RoundFiveScreen> {
  late final RoundFiveController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? RoundFiveController(health: widget.health);
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RoundTwoScreen(
      health: widget.health,
      controller: _controller,
      fieldLayer: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          MoonLayer(controller: _controller),
          CapsuleFxLayer(controller: _controller),
        ],
      ),
      onVictory: widget.onVictory,
    );
  }
}
