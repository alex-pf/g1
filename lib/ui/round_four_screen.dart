/// Экран раунда 4 «Хрупкие гиганты» (US-04, issue #8).
///
/// Тонкая обёртка над [RoundTwoScreen]: весь игровой контур — тикер,
/// HUD (жизни и таймер в безопасных зонах), мультитач-отбивание астероидов
/// и оверлеи победы/поражения — делает сам [RoundTwoScreen]. Этот экран
/// только передаёт контроллер раунда 4 ([RoundFourController]) и слой
/// Луны ([MoonLayer]) между Землёй и астероидами.
///
/// Своего тикера, HUD и обработки касаний здесь нет: всё это делает
/// RoundTwoScreen.
library;

import 'package:material_ui/material_ui.dart';

import '../game/health/planet_health.dart';
import '../game/round4/round_four_controller.dart';
import 'moon_layer.dart';
import 'round_two_screen.dart';

/// Экран раунда 4: хрупкие гиганты раскалываются резким ударом
/// (от 900 pt/с) на 3–4 осколка, плавно ведутся касанием, а осколок
/// снимает 1/4 звезды при попадании в Землю или Луну.
class RoundFourScreen extends StatefulWidget {
  const RoundFourScreen({super.key, required this.health, this.controller, this.onVictory});

  final PlanetHealth health;

  /// Контроллер раунда 4; если не передан, создаётся внутри экрана
  /// (и тогда же освобождается). В тестах передаётся снаружи.
  final RoundFourController? controller;

  /// Вызывается один раз при переходе из игры в победу.
  final VoidCallback? onVictory;

  @override
  State<RoundFourScreen> createState() => _RoundFourScreenState();
}

class _RoundFourScreenState extends State<RoundFourScreen> {
  late final RoundFourController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? RoundFourController(health: widget.health);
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
