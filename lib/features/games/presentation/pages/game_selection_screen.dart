import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../players/data/repositories/player_repository.dart';
import '../../../players/domain/entities/player_stats.dart';
import '../providers/game_provider.dart';
import 'game_screen.dart';

class GameSelectionScreen extends StatefulWidget {
  const GameSelectionScreen({super.key, this.loadCurrentPlayer});

  final Future<PlayerEntity?> Function()? loadCurrentPlayer;

  @override
  State<GameSelectionScreen> createState() => _GameSelectionScreenState();
}

class _GameSelectionScreenState extends State<GameSelectionScreen> {
  static const _modes = [
    ('BOLA 8', 'Bola 8', 'assets/balls/bola_8.png', Colors.white),
    ('BOLA 9', 'Bola 9', 'assets/balls/bola_9.png', Colors.amber),
    ('BOLA 10', 'Bola 10', 'assets/balls/bola_10.png', Colors.blueAccent),
  ];

  GameMode? _activeMode = GameMode.training;
  PlayerEntity? _currentPlayer;
  bool _loadingPlayer = false;
  String? _playerLoadError;
  String? _playerLoadMessage;
  int _playerLoadGeneration = 0;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final selectedGameType = context.watch<GameProvider>().gameType;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'RETAS / TRAINING',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.2),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MODALIDAD',
              style: TextStyle(
                color: Colors.white38,
                fontSize: 11,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            _ModeCard(
              title: 'TRAINING',
              subtitle: 'Práctica libre; no suma estadísticas',
              icon: Icons.sports_score,
              color: primary,
              selected: _activeMode == GameMode.training,
              onTap: () => _toggleMode(GameMode.training),
            ),
            const SizedBox(height: 12),
            _ModeCard(
              title: 'RETA',
              subtitle: 'Registra partidas en tus estadísticas',
              icon: Icons.people,
              color: primary,
              selected: _activeMode == GameMode.challenge,
              onTap: () => _toggleMode(GameMode.challenge),
            ),
            if (_loadingPlayer)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(),
              ),
            if (_playerLoadError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _playerLoadError!,
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontSize: 12,
                  ),
                ),
              ),
            if (_playerLoadMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _playerLoadMessage!,
                  style: const TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 12,
                  ),
                ),
              ),
            const SizedBox(height: 28),
            Text(
              'TIPO DE JUEGO',
              style: TextStyle(
                color: Colors.white38,
                fontSize: 11,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.builder(
                itemCount: _modes.length,
                itemBuilder: (_, i) {
                  final (title, mode, image, color) = _modes[i];
                  return _GameCard(
                    title: title,
                    mode: mode,
                    imagePath: image,
                    color: color,
                    onTap: () => context.read<GameProvider>().setGameType(mode),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed:
                    _activeMode == null ||
                            _loadingPlayer ||
                            (_activeMode == GameMode.challenge &&
                                _currentPlayer == null)
                        ? null
                        : () => _goToMatch(context),
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  _activeMode == null
                      ? 'ACTIVA RETA O TRAINING'
                      : 'INICIAR ${_activeMode == GameMode.challenge ? 'RETA' : 'TRAINING'} · ${selectedGameType.toUpperCase()}',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleMode(GameMode mode) async {
    final isDeactivating = _activeMode == mode;
    final generation = ++_playerLoadGeneration;
    setState(() {
      _activeMode = isDeactivating ? null : mode;
      _playerLoadError = null;
      _playerLoadMessage = null;
      _loadingPlayer = false;
      if (mode == GameMode.challenge) {
        _currentPlayer = null;
        _loadingPlayer = !isDeactivating;
      }
    });

    if (mode != GameMode.challenge || isDeactivating) return;
    await _loadPlayer(generation);
  }

  Future<void> _loadPlayer(int generation) async {
    try {
      final recovered = await context.read<GameProvider>().recoverPendingReta();
      if (!mounted || generation != _playerLoadGeneration) return;
      final player =
          await (widget.loadCurrentPlayer ??
              PlayerRepository().getCurrentAuthenticatedPlayer)();
      if (!mounted || generation != _playerLoadGeneration) return;
      setState(() {
        _currentPlayer = player;
        _loadingPlayer = false;
        if (recovered) {
          _playerLoadMessage = 'Se confirmó la partida pendiente anterior.';
        }
        if (player == null) {
          _playerLoadError =
              'Inicia sesión con una cuenta de jugador registrada para guardar tus estadísticas.';
        }
      });
    } catch (error) {
      if (!mounted || generation != _playerLoadGeneration) return;
      setState(() {
        _loadingPlayer = false;
        _playerLoadError =
            'No se pudo confirmar la partida pendiente o cargar el perfil. '
            'Comprueba la conexión y vuelve a activar Reta: $error';
      });
    }
  }

  Future<void> _goToMatch(BuildContext context) async {
    final provider = context.read<GameProvider>();
    final mode = _activeMode!;
    provider.startSession(
      mode: mode,
      currentPlayer: mode == GameMode.challenge ? _currentPlayer : null,
    );
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => ChangeNotifierProvider<GameProvider>.value(
              value: provider,
              child: const GameScreen(),
            ),
      ),
    );
    if (!mounted || mode != GameMode.challenge || _activeMode != mode) return;
    final generation = ++_playerLoadGeneration;
    setState(() {
      _currentPlayer = null;
      _loadingPlayer = true;
      _playerLoadError = null;
      _playerLoadMessage = null;
    });
    await _loadPlayer(generation);
  }
}

class _ModeCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool selected;

  const _ModeCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? color : color.withValues(alpha: 0.4),
          width: selected ? 2.5 : 1.5,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              foregroundColor: selected ? Colors.black : color,
              backgroundColor: selected ? color : Colors.transparent,
              side: BorderSide(color: color),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            child: Text(selected ? 'DESACTIVAR' : 'ACTIVAR'),
          ),
        ],
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  final String title;
  final String mode;
  final String imagePath;
  final Color color;
  final VoidCallback onTap;

  const _GameCard({
    required this.title,
    required this.mode,
    required this.imagePath,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final selected = context.watch<GameProvider>().gameType == mode;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? color : color.withValues(alpha: 0.2),
            width: selected ? 2.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withValues(alpha: 0.3)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Image.asset(
                  imagePath,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Icon(Icons.help, color: color),
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    selected ? 'Seleccionado' : 'Tocar para seleccionar',
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle, color: color, size: 26),
          ],
        ),
      ),
    );
  }
}
