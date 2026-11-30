import 'package:app_integral_complete/features/games/presentation/providers/game_provider.dart';
import 'package:app_integral_complete/features/games/presentation/pages/games_page.dart';
import 'package:app_integral_complete/features/games/presentation/pages/game_screen.dart';
import 'package:app_integral_complete/features/games/presentation/pages/game_selection_screen.dart';
import 'package:app_integral_complete/features/games/data/repositories/reta_repository.dart';
import 'package:app_integral_complete/features/players/domain/entities/player_stats.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  group('GameProvider statistics', () {
    test(
      'training updates the score without recording player statistics',
      () async {
        final repository = _RecordingRetaRepository();
        final provider = GameProvider(retaRepository: repository);
        provider.startSession(mode: GameMode.training);
        provider.setGamesPerSet(1);
        provider.toggleBall(1);

        final progress = await provider.incrementPlayerGame(
          method: GameWinMethod.normal,
        );

        expect(repository.records, isEmpty);
        expect(progress, (setFinished: true, matchFinished: false));
        expect(provider.playerSets, 1);
      },
    );

    test(
      'reta records the logged-in player result and selected win method',
      () async {
        final repository = _RecordingRetaRepository();
        final provider = GameProvider(retaRepository: repository);
        provider.startSession(
          mode: GameMode.challenge,
          currentPlayer: const PlayerEntity(
            id: 42,
            cloudId: 'player-42',
            name: 'Jugador',
          ),
        );
        provider.setTargetSets(1);
        provider.setGamesPerSet(1);
        provider.toggleBall(9);

        final progress = await provider.incrementPlayerGame(
          method: GameWinMethod.goldenBreak,
        );

        expect(repository.records, hasLength(1));
        expect(repository.records.single.playerId, 'player-42');
        expect(repository.records.single.won, isTrue);
        expect(repository.records.single.method, 'golden_break');
        expect(progress, (setFinished: true, matchFinished: true));
      },
    );

    test(
      'a rival game is recorded as a loss for the authenticated player',
      () async {
        final repository = _RecordingRetaRepository();
        final provider = GameProvider(retaRepository: repository);
        provider.startSession(
          mode: GameMode.challenge,
          currentPlayer: const PlayerEntity(
            id: 7,
            cloudId: 'player-7',
            name: 'Jugador',
          ),
        );
        provider.setGamesPerSet(1);

        await provider.incrementOpponentGame();

        expect(repository.records, hasLength(1));
        expect(repository.records.single.playerId, 'player-7');
        expect(repository.records.single.won, isFalse);
      },
    );

    test(
      'a failed confirmation leaves the score unchanged and retries the same result',
      () async {
        final repository = _RecordingRetaRepository()..failNext = true;
        final provider = GameProvider(retaRepository: repository);
        provider.startSession(
          mode: GameMode.challenge,
          currentPlayer: const PlayerEntity(
            cloudId: 'player-1',
            name: 'Jugador',
          ),
        );
        provider.toggleBall(1);

        await expectLater(
          provider.incrementPlayerGame(method: GameWinMethod.combination),
          throwsStateError,
        );
        expect(provider.playerGames, 0);
        expect(provider.hasPendingGame, isTrue);
        await expectLater(provider.incrementOpponentGame(), throwsStateError);

        await provider.retryPendingGame();
        expect(provider.playerGames, 1);
        expect(provider.hasPendingGame, isFalse);
        expect(repository.records.single.method, 'combination');
      },
    );
  });

  testWidgets('games route opens Retas/Training selection directly', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: GamesPage()));

    expect(find.text('RETAS / TRAINING'), findsOneWidget);
    expect(find.text('PARTIDAS'), findsNothing);
    expect(find.text('DESACTIVAR'), findsOneWidget);
    expect(find.text('ACTIVAR'), findsOneWidget);

    await tester.tap(find.text('DESACTIVAR'));
    await tester.pump();

    expect(find.text('ACTIVA RETA O TRAINING'), findsOneWidget);
    expect(find.text('DESACTIVAR'), findsNothing);
    expect(find.text('ACTIVAR'), findsNWidgets(2));
  });

  testWidgets('manual set and game targets default to one and seven', (
    tester,
  ) async {
    final provider = GameProvider();
    provider.startSession(mode: GameMode.training);
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider.value(
          value: provider,
          child: const GameScreen(),
        ),
      ),
    );

    expect(find.text('SETS A JUGAR'), findsOneWidget);
    expect(find.text('PARTIDAS PARA GANAR CADA SET'), findsOneWidget);
    await tester.tap(find.text('MANUAL'));
    await tester.pump();

    final fields =
        tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields, hasLength(2));
    expect(fields[0].controller?.text, '1');
    expect(fields[1].controller?.text, '7');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'training permits a win without marked balls and offers win methods',
    (tester) async {
      final provider = GameProvider();
      provider.startSession(mode: GameMode.training);
      provider.setGameType('Bola 8');
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider.value(
            value: provider,
            child: const GameScreen(),
          ),
        ),
      );

      await tester.tap(find.text('¡GANE LA PARTIDA!'));
      await tester.pumpAndSettle();
      expect(find.text('Combinación'), findsOneWidget);
      expect(find.text('Bola 8 anticipada del rival'), findsOneWidget);
      expect(find.text('Golden break'), findsOneWidget);
      await tester.tap(find.text('Bola 8 anticipada del rival'));
      await tester.pumpAndSettle();
      expect(provider.playerGames, 1);
      expect(find.text('PARTIDA GANADA'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('returning to Reta rechecks an unconfirmed game', (tester) async {
    final repository = _RecordingRetaRepository();
    final provider = GameProvider(retaRepository: repository);
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider.value(
          value: provider,
          child: GameSelectionScreen(
            loadCurrentPlayer:
                () async =>
                    const PlayerEntity(cloudId: 'player-1', name: 'Jugador'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ACTIVAR'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('INICIAR RETA'));
    await tester.pumpAndSettle();

    repository.failNext = true;
    await tester.ensureVisible(find.text('RIVAL GANÓ PARTIDA'));
    await tester.tap(find.text('RIVAL GANÓ PARTIDA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SÍ'));
    await tester.pumpAndSettle();
    expect(provider.hasPendingGame, isTrue);
    repository.failRecovery = true;
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SALIR'));
    await tester.pumpAndSettle();

    expect(repository.recoveryCalls, 2);
    final start = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'INICIAR RETA · BOLA 9'),
    );
    expect(start.onPressed, isNull);
    expect(find.textContaining('No se pudo confirmar'), findsOneWidget);
  });
}

class _RecordingRetaRepository extends RetaRepository {
  bool failNext = false;
  bool failRecovery = false;
  int recoveryCalls = 0;
  final records = <({String playerId, bool won, String method})>[];

  @override
  Future<bool> recoverPending() async {
    recoveryCalls++;
    if (failRecovery) throw StateError('Sin conexión');
    return false;
  }

  @override
  Future<void> record({
    required String playerId,
    required String gameType,
    required bool won,
    required String method,
    required int playerScore,
    required int opponentScore,
    required double accuracy,
  }) async {
    if (failNext) {
      failNext = false;
      throw StateError('Sin conexión');
    }
    records.add((playerId: playerId, won: won, method: method));
  }
}
