import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/game_provider.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late final TextEditingController _setsController;
  late final TextEditingController _gamesController;
  bool _freeSets = true;
  bool _validSetCount = true;
  bool _validGamesPerSet = true;

  @override
  void initState() {
    super.initState();
    _setsController = TextEditingController(text: '1');
    _gamesController = TextEditingController(text: '7');
  }

  @override
  void dispose() {
    _setsController.dispose();
    _gamesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gameProv = context.watch<GameProvider>();
    final primary = Theme.of(context).colorScheme.primary;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || gameProv.isSaving) return;
        final shouldPop = await _showExitConfirmation(context);
        if (shouldPop ?? false) {
          if (context.mounted) Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            gameProv.gameType.toUpperCase(),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              letterSpacing: 2,
              fontSize: 14,
            ),
          ),
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed:
                gameProv.isSaving
                    ? null
                    : () async {
                      final shouldPop = await _showExitConfirmation(context);
                      if (shouldPop ?? false) {
                        if (context.mounted) Navigator.of(context).pop();
                      }
                    },
          ),
        ),
        body: Column(
          children: [
            _buildTargetSelector(gameProv, primary),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    _buildScoreBoard(gameProv, primary),
                    if (gameProv.gameType == 'Bola 8') ...[
                      const SizedBox(height: 12),
                      _buildEarlyEightButton(context, gameProv, primary),
                    ],
                    const SizedBox(height: 10),
                    const Divider(
                      color: Colors.white10,
                      indent: 30,
                      endIndent: 30,
                    ),
                    const SizedBox(height: 10),
                    _buildBallGrid(gameProv, primary),
                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ),
            _buildActionButtons(context, gameProv, primary),
          ],
        ),
      ),
    );
  }

  Widget _buildBallGrid(GameProvider gameProv, Color primary) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 90,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1,
      ),
      itemCount: gameProv.maxBalls,
      itemBuilder: (context, index) {
        final num = index + 1;
        final isPotted = gameProv.pottedBalls.contains(num);
        final isTargetBall =
            (gameProv.gameType == 'Bola 9' && num == 9) ||
            (gameProv.gameType == 'Bola 10' && num == 10) ||
            (gameProv.gameType == 'Bola 8' && num == 8);
        final activeColor = isTargetBall ? Colors.amber : Colors.green;

        return GestureDetector(
          onTap:
              gameProv.isSaving || gameProv.hasPendingGame
                  ? null
                  : () {
                    HapticFeedback.mediumImpact();
                    gameProv.toggleBall(num);
                  },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(21),
              color:
                  isPotted
                      ? Colors.transparent
                      : Colors.white.withValues(alpha: 0.03),
              border: Border.all(
                color:
                    isPotted
                        ? activeColor
                        : Colors.white.withValues(alpha: 0.15),
                width: isPotted ? 3 : 1.5,
              ),
              boxShadow:
                  isPotted
                      ? [
                        BoxShadow(
                          color:
                              isTargetBall
                                  ? Colors.amber.withValues(alpha: 0.6)
                                  : Colors.green.withValues(alpha: 0.6),
                          blurRadius: 15,
                          spreadRadius: 2,
                        ),
                      ]
                      : [],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ColorFiltered(
                colorFilter:
                    isPotted
                        ? const ColorFilter.mode(
                          Colors.transparent,
                          BlendMode.multiply,
                        )
                        : const ColorFilter.matrix(<double>[
                          0.45,
                          0.25,
                          0.15,
                          0,
                          0,
                          0.45,
                          0.25,
                          0.15,
                          0,
                          0,
                          0.45,
                          0.25,
                          0.15,
                          0,
                          0,
                          0,
                          0,
                          0,
                          1,
                          0,
                        ]),
                child: Image.asset(
                  'assets/balls/bola_$num.png',
                  fit: BoxFit.cover,
                  errorBuilder:
                      (_, _, _) => Center(
                        child: Text(
                          '$num',
                          style: TextStyle(
                            color: isPotted ? Colors.white : Colors.grey[800],
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildScoreBoard(GameProvider gameProv, Color primary) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _scoreItem(
          gameProv.player1Name,
          gameProv.playerGames,
          gameProv.playerSets,
          primary,
        ),
        _accuracyCircle(gameProv.accuracy, primary),
        _scoreItem(
          gameProv.player2Name,
          gameProv.opponentGames,
          gameProv.opponentSets,
          Colors.redAccent,
        ),
      ],
    );
  }

  Widget _scoreItem(String label, int games, int sets, Color color) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          '$games',
          style: TextStyle(
            color: color,
            fontSize: 45,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          'SETS $sets',
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
      ],
    );
  }

  Widget _accuracyCircle(double acc, Color color) {
    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 55,
              height: 55,
              child: CircularProgressIndicator(
                value: acc / 100,
                color: color,
                backgroundColor: Colors.white10,
                strokeWidth: 5,
              ),
            ),
            Text(
              '${acc.toStringAsFixed(0)}%',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'PUNTERÍA',
          style: TextStyle(
            color: Colors.white,
            fontSize: 8,
            letterSpacing: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildTargetSelector(GameProvider gameProv, Color primary) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'SETS A JUGAR',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              ChoiceChip(
                label: const Text('LIBRE'),
                selected: _freeSets,
                onSelected:
                    gameProv.isSaving || gameProv.hasPendingGame
                        ? null
                        : (_) {
                          setState(() {
                            _freeSets = true;
                            _validSetCount = true;
                          });
                          gameProv.setTargetSets(null);
                        },
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('MANUAL'),
                selected: !_freeSets,
                onSelected:
                    gameProv.isSaving || gameProv.hasPendingGame
                        ? null
                        : (_) {
                          final value = int.tryParse(_setsController.text);
                          setState(() {
                            _freeSets = false;
                            _validSetCount =
                                value != null &&
                                value > 0 &&
                                value <= 99 &&
                                value.isOdd;
                          });
                          if (_validSetCount) gameProv.setTargetSets(value);
                        },
              ),
              if (!_freeSets) ...[
                const SizedBox(width: 8),
                SizedBox(
                  width: 58,
                  child: TextField(
                    controller: _setsController,
                    enabled: !gameProv.isSaving && !gameProv.hasPendingGame,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '1',
                      contentPadding: EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 4,
                      ),
                    ),
                    onChanged: (text) {
                      final value = int.tryParse(text);
                      final valid =
                          value != null &&
                          value > 0 &&
                          value <= 99 &&
                          value.isOdd;
                      setState(() => _validSetCount = valid);
                      if (valid) gameProv.setTargetSets(value);
                    },
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'PARTIDAS PARA GANAR CADA SET',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              SizedBox(
                width: 58,
                child: TextField(
                  controller: _gamesController,
                  enabled: !gameProv.isSaving && !gameProv.hasPendingGame,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '7',
                    contentPadding: EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 4,
                    ),
                  ),
                  onChanged: (text) {
                    final value = int.tryParse(text);
                    final valid = value != null && value > 0 && value <= 99;
                    setState(() => _validGamesPerSet = valid);
                    if (valid) gameProv.setGamesPerSet(value);
                  },
                ),
              ),
            ],
          ),
          if (!_validSetCount || !_validGamesPerSet)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Sets: número impar de 1 a 99. Partidas: número de 1 a 99.',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildActionButtons(
    BuildContext context,
    GameProvider gameProv,
    Color primary,
  ) {
    final settingsValid = _validSetCount && _validGamesPerSet;
    if (gameProv.hasPendingGame || gameProv.isSaving) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(25, 20, 25, 35),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed:
                gameProv.isSaving
                    ? null
                    : () => _retryPending(context, gameProv),
            child: Text(
              gameProv.isSaving
                  ? 'CONFIRMANDO EN LÍNEA...'
                  : 'REINTENTAR PARTIDA PENDIENTE',
            ),
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(25, 20, 25, 35),
      decoration: const BoxDecoration(
        color: Color(0xFF0D0D0D),
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed:
                  settingsValid
                      ? () => _showRivalWinConfirm(context, gameProv, primary)
                      : null,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.red),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              child: const Text(
                'RIVAL GANÓ PARTIDA',
                style: TextStyle(color: Colors.red, fontSize: 11),
              ),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: ElevatedButton(
              onPressed:
                  gameProv.canClaimGameWin && settingsValid
                      ? () => _showPlayerWinOptions(context, gameProv)
                      : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                elevation: 0,
              ),
              child: const Text(
                '¡GANE LA PARTIDA!',
                style: TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _retryPending(
    BuildContext context,
    GameProvider gameProv,
  ) async {
    final won = gameProv.pendingPlayerWon;
    final method = gameProv.pendingWinMethod;
    try {
      final progress = await gameProv.retryPendingGame();
      if (context.mounted) {
        _showSummaryDialog(
          context,
          gameProv,
          isMatchFinished: progress.matchFinished,
          isSetFinished: progress.setFinished,
          isRivalWin: !won,
          winMethod: method,
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se confirmó la partida; reintenta con conexión: $error',
            ),
          ),
        );
      }
    }
  }

  Future<void> _showPlayerWinOptions(
    BuildContext context,
    GameProvider gameProv,
  ) async {
    final method = await showDialog<GameWinMethod>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            backgroundColor: const Color(0xFF1B1B1B),
            title: const Text(
              '¿CÓMO GANASTE LA PARTIDA?',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children:
                  GameWinMethod.values
                      .where(
                        (method) =>
                            method != GameWinMethod.earlyEight ||
                            gameProv.gameType == 'Bola 8',
                      )
                      .map(
                        (method) => ListTile(
                          dense: true,
                          title: Text(
                            method.label,
                            style: const TextStyle(color: Colors.white),
                          ),
                          onTap: () => Navigator.pop(dialogContext, method),
                        ),
                      )
                      .toList(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('CANCELAR'),
              ),
            ],
          ),
    );
    if (method == null || !context.mounted) return;

    try {
      final progress = await gameProv.incrementPlayerGame(method: method);
      if (context.mounted) {
        _showSummaryDialog(
          context,
          gameProv,
          isMatchFinished: progress.matchFinished,
          isSetFinished: progress.setFinished,
          isRivalWin: false,
          winMethod: method,
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se pudo guardar la estadística de la reta: $error',
            ),
          ),
        );
      }
    }
  }

  Widget _buildEarlyEightButton(
    BuildContext context,
    GameProvider gameProv,
    Color primary,
  ) {
    return TextButton.icon(
      onPressed:
          gameProv.isSaving || gameProv.hasPendingGame
              ? null
              : () => _showConfirmEightLoss(context, gameProv, primary),
      icon: const Icon(
        Icons.warning_amber_rounded,
        color: Colors.orangeAccent,
        size: 20,
      ),
      label: const Text(
        'METÍ LA 8 POR ERROR',
        style: TextStyle(
          color: Colors.orangeAccent,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
      style: TextButton.styleFrom(
        backgroundColor: Colors.orangeAccent.withValues(alpha: 0.15),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _showRivalWinConfirm(
    BuildContext context,
    GameProvider gameProv,
    Color primary,
  ) {
    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1B1B1B),
            title: const Text(
              '¿Rival ganó la partida?',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('NO', style: TextStyle(color: Colors.grey)),
              ),
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  try {
                    final progress = await gameProv.incrementOpponentGame();
                    if (context.mounted) {
                      _showSummaryDialog(
                        context,
                        gameProv,
                        isMatchFinished: progress.matchFinished,
                        isSetFinished: progress.setFinished,
                        isRivalWin: true,
                      );
                    }
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'No se pudo guardar la estadística de la reta: $error',
                          ),
                        ),
                      );
                    }
                  }
                },
                child: Text('SÍ', style: TextStyle(color: primary)),
              ),
            ],
          ),
    );
  }

  void _showConfirmEightLoss(
    BuildContext context,
    GameProvider gameProv,
    Color primary,
  ) {
    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1B1B1B),
            title: const Text(
              '¿Derrota por Bola 8?',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            content: const Text(
              'Confirmas que la bola 8 entró antes de tiempo.',
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'CANCELAR',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  gameProv.loseByEarlyEight();
                  try {
                    final progress = await gameProv.incrementOpponentGame();
                    if (context.mounted) {
                      _showSummaryDialog(
                        context,
                        gameProv,
                        isMatchFinished: progress.matchFinished,
                        isSetFinished: progress.setFinished,
                        isRivalWin: true,
                        isEightLoss: true,
                      );
                    }
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'No se pudo guardar la estadística de la reta: $error',
                          ),
                        ),
                      );
                    }
                  }
                },
                child: const Text(
                  'SÍ, PERDÍ',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
    );
  }

  void _showSummaryDialog(
    BuildContext context,
    GameProvider provider, {
    required bool isMatchFinished,
    bool isSetFinished = false,
    required bool isRivalWin,
    GameWinMethod? winMethod,
    bool isEightLoss = false,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF141414),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(25),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.05)),
            ),
            title: Text(
              isEightLoss
                  ? 'DERROTA BOLA 8'
                  : isRivalWin
                  ? 'PARTIDA RIVAL'
                  : winMethod == GameWinMethod.goldenBreak
                  ? '¡GOLDEN BREAK!'
                  : 'PARTIDA GANADA',
              textAlign: TextAlign.center,
              style: TextStyle(
                color:
                    isEightLoss
                        ? Colors.orange
                        : (winMethod == GameWinMethod.goldenBreak
                            ? Colors.amber
                            : (isRivalWin ? Colors.white : primary)),
                fontWeight: FontWeight.bold,
                fontSize: 18,
                letterSpacing: 1,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Text(
                  'SETS  ${provider.playerSets} - ${provider.opponentSets}',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                if (isSetFinished)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'SET COMPLETADO',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                if (isMatchFinished)
                  Padding(
                    padding: const EdgeInsets.only(top: 15),
                    child: Text(
                      'PARTIDA FINALIZADA',
                      style: TextStyle(
                        color: primary,
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                        letterSpacing: 3,
                      ),
                    ),
                  ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      if (isMatchFinished) {
                        provider.resetMatch();
                        Navigator.pop(context);
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          winMethod == GameWinMethod.goldenBreak
                              ? Colors.amber
                              : primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 40,
                        vertical: 12,
                      ),
                    ),
                    child: Text(
                      isMatchFinished
                          ? 'SALIR AL MENÚ'
                          : isSetFinished
                          ? 'SIGUIENTE SET'
                          : 'SIGUIENTE PARTIDA',
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
    );
  }

  Future<bool?> _showExitConfirmation(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1B1B1B),
            title: const Text(
              '¿Abandonar?',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
            content: Text(
              context.read<GameProvider>().hasPendingGame
                  ? 'Hay una partida pendiente. Si se guardó en el dispositivo, se intentará confirmar al volver a Reta; si falló el almacenamiento local, se perderá. El marcador actual no se conservará.'
                  : 'La partida en curso no se registrará; las partidas finalizadas conservarán sus estadísticas.',
              style: const TextStyle(color: Colors.grey),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text(
                  'VOLVER',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'SALIR',
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
    );
  }
}
