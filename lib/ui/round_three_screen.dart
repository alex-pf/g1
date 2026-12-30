/// Экран раунда 3 «Появление Луны» (US-03, issue #6).
///
/// Тонкая обёртка над [RoundTwoScreen]: весь игровой контур — тикер,
/// HUD (жизни и таймер в безопасных зонах), мультитач-отбивание астероидов
/// и оверлеи победы/поражения — делает сам [RoundTwoScreen]. Этот экран
/// только передаёт контроллер раунда 3 ([RoundThreeController]) и слой
/// Луны ([MoonLayer]) между Землёй и астероидами.
///
/// Своего тикера, HUD и обработки касаний здесь нет: всё это делает
/// RoundTwoScreen.
library;

import 'package:material_ui/material_ui.dart';

import '../game/health/planet_health.dart';
import '../game/round3/round_three_controller.dart';
import 'moon_layer.dart';
import 'round_two_screen.dart';

/// Экран раунда 3: заставка выхода Луны на орбиту, её гравитационное
/// влияние на астероиды и уязвимость спутника (попадание — взрыв,
/// −1 звезда, след удара на поверхности).
class RoundThreeScreen extends StatefulWidget {
  const RoundThreeScreen({super.key, required this.health, this.controller, this.onVictory});

  final PlanetHealth health;

  /// Контроллер раунда 3; если не передан, создаётся внутри экрана
  /// (и тогда же освобождается). В тестах передаётся снаружи.
  final RoundThreeController? controller;

  /// Вызывается один раз при переходе из игры в победу.
  final VoidCallback? onVictory;

  @override
  State<RoundThreeScreen> createState() => _RoundThreeScreenState();
}

class _RoundThreeScreenState extends State<RoundThreeScreen> {
  late final RoundThreeController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? RoundThreeController(health: widget.health);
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
      fieldLayer: MoonLayer(controller: _controller),
      onVictory: widget.onVictory,
    );
  }
}
