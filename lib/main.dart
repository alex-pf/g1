import 'package:material_ui/material_ui.dart';

import 'game/health/planet_health.dart';
import 'ui/game_screen.dart';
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
  bool _roundOneWon = false;

  void _startRoundTwo() => setState(() => _roundOneWon = true);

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
      home: _roundOneWon
          ? RoundTwoScreen(health: _health)
          : GameScreen(health: _health, onVictory: _startRoundTwo),
    );
  }
}
