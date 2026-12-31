import 'package:material_ui/material_ui.dart';

import 'game/health/planet_health.dart';
import 'ui/game_screen.dart';
import 'ui/round_five_screen.dart';
import 'ui/round_four_screen.dart';
import 'ui/round_three_screen.dart';
import 'ui/round_two_screen.dart';

void main() {
  runApp(const G1App());
}

/// G1 — детская игра, первый продукт фабрики Fabric.
class G1App extends StatefulWidget {
  const G1App({super.key});

  @override
  State<G1App> createState() => _G1AppState();
}

class _G1AppState extends State<G1App> {
  final PlanetHealth _health = PlanetHealth();
  /// Номер текущего раунда, 1–5.
  int _round = 1;

  void _startRound(int round) => setState(() => _round = round);

  @override
  void dispose() {
    _health.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'G1',
      theme: ThemeData(
        colorScheme: .fromSeed(
          seedColor: Colors.deepPurple,
          brightness: Brightness.dark,
        ),
      ),
      home: switch (_round) {
        1 => GameScreen(health: _health, onVictory: () => _startRound(2)),
        2 => RoundTwoScreen(health: _health, onVictory: () => _startRound(3)),
        3 => RoundThreeScreen(health: _health, onVictory: () => _startRound(4)),
        4 => RoundFourScreen(health: _health, onVictory: () => _startRound(5)),
        _ => RoundFiveScreen(health: _health),
      },
    );
  }
}
