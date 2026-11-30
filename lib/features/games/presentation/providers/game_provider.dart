import 'package:flutter/foundation.dart';

import '../../../players/domain/entities/player_stats.dart';
import '../../data/repositories/reta_repository.dart';

enum GameMode { training, challenge }

enum GameWinMethod {
  normal('Juego ganado', 'normal'),
  goldenBreak('Golden break', 'golden_break'),
  breakAndRun('Break & Run', 'break_and_run'),
  combination('Combinación', 'combination'),
  opponentFouls('Por faltas del rival', 'fouls'),
  earlyEight('Bola 8 anticipada del rival', 'early_eight');

  const GameWinMethod(this.label, this.code);

  final String label;
  final String code;
}

typedef GameProgress = ({bool setFinished, bool matchFinished});

class GameProvider extends ChangeNotifier {
  GameProvider({RetaRepository? retaRepository})
    : _retaRepository = retaRepository ?? RetaRepository();

  final RetaRepository _retaRepository;

  String _gameType = 'Bola 9';
  int _maxBalls = 9;
  final Set<int> _pottedBalls = {};
  int _playerGames = 0;
  int _opponentGames = 0;
  int _playerSets = 0;
  int _opponentSets = 0;
  int? _targetSets;
  int _gamesPerSet = 7;
  bool _lostByEarlyEight = false;
  GameMode _mode = GameMode.training;

  String? _currentPlayerId;
  ({
    bool won,
    String method,
    int playerScore,
    int opponentScore,
    double accuracy,
  })?
  _pendingGame;
  bool _saving = false;
  String _player1Name = 'TÚ';
  String _player2Name = 'RIVAL';

  String get gameType => _gameType;
  int get maxBalls => _maxBalls;
  int get playerGames => _playerGames;
  int get opponentGames => _opponentGames;
  int get playerSets => _playerSets;
  int get opponentSets => _opponentSets;
  int? get targetSets => _targetSets;
  int get gamesPerSet => _gamesPerSet;
  GameMode get mode => _mode;
  Set<int> get pottedBalls => _pottedBalls;
  bool get lostByEarlyEight => _lostByEarlyEight;
  String get player1Name => _player1Name;
  String get player2Name => _player2Name;
  bool get isSaving => _saving;
  bool get hasPendingGame => _pendingGame != null;
  bool get pendingPlayerWon => _pendingGame?.won ?? false;
  GameWinMethod? get pendingWinMethod {
    final code = _pendingGame?.method;
    for (final method in GameWinMethod.values) {
      if (method.code == code) return method;
    }
    return null;
  }

  bool get canClaimGameWin => !_lostByEarlyEight;

  Future<bool> recoverPendingReta() => _retaRepository.recoverPending();

  bool get isGoldenBreak {
    if (_gameType != 'Bola 9') return false;
    return _pottedBalls.contains(9) && _pottedBalls.length <= 2;
  }

  double get accuracy {
    if (_pottedBalls.isEmpty) return 0.0;
    final totalTargetBalls = (_gameType == 'Bola 8') ? 15 : _maxBalls;
    return (_pottedBalls.length / totalTargetBalls) * 100;
  }

  void setGameType(String type) {
    _gameType = type;
    _maxBalls = (type == 'Bola 8') ? 15 : (type == 'Bola 9' ? 9 : 10);
    resetRack();
    notifyListeners();
  }

  void setTargetSets(int? value) {
    if (value != null && (value < 1 || value > 99 || value.isEven)) {
      throw ArgumentError.value(
        value,
        'value',
        'Debe ser un número impar entre 1 y 99.',
      );
    }
    _targetSets = value;
    notifyListeners();
  }

  void setGamesPerSet(int value) {
    if (value < 1 || value > 99) {
      throw ArgumentError.value(value, 'value', 'Debe estar entre 1 y 99.');
    }
    _gamesPerSet = value;
    notifyListeners();
  }

  void startSession({required GameMode mode, PlayerEntity? currentPlayer}) {
    if (mode == GameMode.challenge &&
        (currentPlayer?.cloudId == null || currentPlayer!.cloudId!.isEmpty)) {
      throw StateError(
        'La reta requiere el perfil del jugador que inició sesión.',
      );
    }
    _mode = mode;
    _currentPlayerId =
        mode == GameMode.challenge ? currentPlayer!.cloudId : null;
    _player1Name =
        mode == GameMode.challenge ? currentPlayer!.displayName : 'TÚ';
    _player2Name = 'RIVAL';
    _playerGames = 0;
    _opponentGames = 0;
    _playerSets = 0;
    _opponentSets = 0;
    _targetSets = null;
    _gamesPerSet = 7;
    _pendingGame = null;
    resetRack();
    notifyListeners();
  }

  void toggleBall(int ballNumber) {
    if (_pottedBalls.contains(ballNumber)) {
      _pottedBalls.remove(ballNumber);
    } else {
      _pottedBalls.add(ballNumber);
    }
    notifyListeners();
  }

  void loseByEarlyEight() {
    _lostByEarlyEight = true;
    notifyListeners();
  }

  Future<GameProgress> incrementPlayerGame({
    required GameWinMethod method,
  }) async {
    return _recordGame(won: true, method: method.code);
  }

  Future<GameProgress> incrementOpponentGame() async {
    return _recordGame(
      won: false,
      method: _lostByEarlyEight ? 'own_early_eight' : 'rival',
    );
  }

  Future<GameProgress> _recordGame({
    required bool won,
    required String method,
  }) async {
    if (_saving || _pendingGame != null) {
      throw StateError('Confirma primero la partida pendiente.');
    }
    _pendingGame = (
      won: won,
      method: method,
      playerScore: _playerGames + (won ? 1 : 0),
      opponentScore: _opponentGames + (won ? 0 : 1),
      accuracy: accuracy,
    );
    return retryPendingGame();
  }

  Future<GameProgress> retryPendingGame() async {
    final pending = _pendingGame;
    if (_saving || pending == null) {
      throw StateError('No hay una partida pendiente para confirmar.');
    }
    _saving = true;
    notifyListeners();
    try {
      if (_mode == GameMode.challenge) {
        await _retaRepository.record(
          playerId: _currentPlayerId!,
          gameType: _gameType,
          won: pending.won,
          method: pending.method,
          playerScore: pending.playerScore,
          opponentScore: pending.opponentScore,
          accuracy: pending.accuracy,
        );
      }
      _playerGames = pending.playerScore;
      _opponentGames = pending.opponentScore;
      _pendingGame = null;
      final progress = _finishGameIfNeeded(playerWon: pending.won);
      resetRack();
      return progress;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }

  GameProgress _finishGameIfNeeded({required bool playerWon}) {
    if (_playerGames < _gamesPerSet && _opponentGames < _gamesPerSet) {
      return (setFinished: false, matchFinished: false);
    }

    if (playerWon) {
      _playerSets++;
    } else {
      _opponentSets++;
    }
    _playerGames = 0;
    _opponentGames = 0;

    final setsNeeded = _targetSets == null ? null : (_targetSets! ~/ 2) + 1;
    final matchFinished =
        setsNeeded != null &&
        (_playerSets >= setsNeeded || _opponentSets >= setsNeeded);
    return (setFinished: true, matchFinished: matchFinished);
  }

  void resetRack() {
    _pottedBalls.clear();
    _lostByEarlyEight = false;
    notifyListeners();
  }

  void resetMatch() {
    _playerGames = 0;
    _opponentGames = 0;
    _playerSets = 0;
    _opponentSets = 0;
    resetRack();
    notifyListeners();
  }
}
