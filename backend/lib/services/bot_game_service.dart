import 'package:uuid/uuid.dart';

import '../engine/bot_engine.dart';
import '../engine/check_evaluator.dart';
import '../engine/move_validator.dart';
import '../engine/piece_rule_registry.dart';
import '../engine/xiangqi_board.dart';
import '../models/api_error.dart';
import '../models/bot_game_model.dart';
import '../models/chess_models.dart';
import '../models/match_history_model.dart';
import '../repositories/interfaces.dart';
import 'keyed_lock.dart';
import 'room_service.dart';

typedef BotMoveFinder = Future<ChessMove?> Function(
  List<BoardPiece> pieces,
  ChessSide side,
  BotLevel level,
  Duration budget,
);

/// Games against the computer (MC-108, MC-132 to MC-134).
class BotGameService {
  static const Set<int> allowedMinutes = {5, 10, 15, 30};
  static const Duration maxThinking = Duration(seconds: 5);
  static const Duration hintThinking = Duration(seconds: 3);

  final BotGameRepository repository;
  final RoomService roomService;
  final BotMoveFinder findMove;
  final MoveValidator validator;
  final CheckEvaluator checkEvaluator;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final KeyedLock _userLock = KeyedLock();

  BotGameService({
    required this.repository,
    required this.roomService,
    BotMoveFinder? findMove,
    MoveValidator? validator,
    CheckEvaluator? checkEvaluator,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : findMove = findMove ?? searchBotMove,
        validator = validator ?? MoveValidator(),
        checkEvaluator = checkEvaluator ??
            CheckEvaluator(PieceRuleRegistry.assignedDefaults()),
        _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  /// Undos and hints per game for each level (MC-117); null means no limit.
  static int? allowanceFor(BotLevel level) {
    return switch (level) {
      BotLevel.easy => null,
      BotLevel.medium => 3,
      BotLevel.hard => 0,
    };
  }

  Future<Map<String, dynamic>> create({
    required String userId,
    required String level,
    String color = 'red',
    int? timeMinutes = 10,
    bool discardExisting = false,
  }) {
    final errors = <String, String>{};
    if (!BotLevel.values.any((item) => item.name == level)) {
      errors['level'] = 'Mức độ không hợp lệ.';
    }
    if (color != 'red' && color != 'black') {
      errors['color'] = 'Màu quân không hợp lệ.';
    }
    final minutes = timeMinutes == 0 ? null : timeMinutes;
    if (minutes != null && !allowedMinutes.contains(minutes)) {
      errors['timeMinutes'] =
          'Thời gian chỉ nhận 5, 10, 15, 30 phút hoặc không giới hạn.';
    }
    if (errors.isNotEmpty) {
      throw CreateRoomRequest.invalid(errors);
    }

    return _userLock.synchronized(userId, () async {
      if (await roomService.openRoomIdOf(userId) != null) {
        throw const ApiException(
          statusCode: 409,
          code: 'ALREADY_IN_ROOM',
          message: 'Bạn đang ở một phòng khác.',
        );
      }
      final unfinished = await _unfinishedOf(userId);
      if (unfinished.isNotEmpty) {
        if (!discardExisting) {
          throw ApiException(
            statusCode: 409,
            code: 'BOT_GAME_UNFINISHED',
            message: 'Bạn còn một ván dở với máy. Bỏ ván đó để tạo ván mới?',
            details: {'gameId': unfinished.first.id},
          );
        }
        for (final game in unfinished) {
          await repository.delete(game.id);
        }
      }

      final now = _clock();
      final initialTimeMs = (minutes ?? 0) * 60 * 1000;
      var game = BotGameModel(
        id: _uuid.v4(),
        userId: userId,
        level: BotLevel.fromValue(level),
        playerColor: ChessSide.fromValue(color),
        status: BotGameStatus.active,
        moves: const [],
        initialTimeMs: initialTimeMs,
        redRemainingMs: initialTimeMs,
        blackRemainingMs: initialTimeMs,
        turnStartedAt: now,
        createdAt: now,
        updatedAt: now,
      );
      await repository.upsert(game);

      ChessMove? botMove;
      if (game.playerColor == ChessSide.black) {
        (game, botMove) = await _playBot(game);
      }
      return view(game, botMove: botMove);
    });
  }

  /// MC-108. The player's move, answered by the computer's move.
  Future<Map<String, dynamic>> move({
    required String userId,
    required String gameId,
    required ChessMove move,
  }) {
    return _userLock.synchronized(userId, () async {
      var game = await _settle(await _require(userId, gameId));
      _requireActive(game);
      if (game.activeTurn != game.playerColor) {
        // The computer still owes a move, e.g. after a server restart.
        final (next, botMove) = await _playBot(game);
        return view(next, botMove: botMove);
      }

      final validation = validator.validateMove(
        game.board,
        move,
        activeTurn: game.playerColor,
      );
      if (!validation.isValid) {
        throw ApiException(
          statusCode: 422,
          code: validation.reasonCode ?? 'ILLEGAL_MOVE',
          message: validation.message ?? 'Nước đi không hợp lệ.',
        );
      }

      game = await _apply(_spendTime(game), move);
      ChessMove? botMove;
      if (game.status == BotGameStatus.active) {
        (game, botMove) = await _playBot(game);
      }
      return view(game, botMove: botMove);
    });
  }

  Future<Map<String, dynamic>> get({
    required String userId,
    required String gameId,
  }) {
    return _userLock.synchronized(userId, () async {
      return view(await _settle(await _require(userId, gameId)));
    });
  }

  /// The unfinished game of this user.
  Future<Map<String, dynamic>> current(String userId) {
    return _userLock.synchronized(userId, () async {
      final unfinished = await _unfinishedOf(userId);
      if (unfinished.isEmpty) {
        throw _notFound();
      }
      return view(await _settle(unfinished.first));
    });
  }

  /// MC-132. Stops the clock and keeps the game.
  Future<Map<String, dynamic>> pause({
    required String userId,
    required String gameId,
  }) {
    return _userLock.synchronized(userId, () async {
      var game = await _settle(await _require(userId, gameId));
      _requireActive(game);
      game = _spendTime(game).copyWith(
        status: BotGameStatus.paused,
        clearTurnStartedAt: true,
      );
      await repository.upsert(game);
      return view(game);
    });
  }

  Future<Map<String, dynamic>> resume({
    required String userId,
    required String gameId,
  }) {
    return _userLock.synchronized(userId, () async {
      var game = await _require(userId, gameId);
      if (game.status != BotGameStatus.paused) {
        throw const ApiException(
          statusCode: 409,
          code: 'GAME_NOT_PAUSED',
          message: 'Ván này không ở trạng thái tạm dừng.',
        );
      }
      if (await roomService.openRoomIdOf(userId) != null) {
        throw const ApiException(
          statusCode: 409,
          code: 'ALREADY_IN_ROOM',
          message: 'Bạn đang ở một phòng khác.',
        );
      }
      game = game.copyWith(
        status: BotGameStatus.active,
        turnStartedAt: _clock(),
        updatedAt: _clock(),
      );
      await repository.upsert(game);
      ChessMove? botMove;
      if (game.activeTurn != game.playerColor) {
        (game, botMove) = await _playBot(game);
      }
      return view(game, botMove: botMove);
    });
  }

  Future<Map<String, dynamic>> resign({
    required String userId,
    required String gameId,
  }) {
    return _userLock.synchronized(userId, () async {
      final game = await _require(userId, gameId);
      if (game.status == BotGameStatus.finished) {
        throw _notActive();
      }
      final finished = await _finish(
        game,
        game.playerColor.opposite,
        MatchEndReason.resign,
      );
      return view(finished);
    });
  }

  /// MC-133. Takes back one pair of moves.
  Future<Map<String, dynamic>> undo({
    required String userId,
    required String gameId,
  }) {
    return _userLock.synchronized(userId, () async {
      var game = await _settle(await _require(userId, gameId));
      _requireActive(game);
      _checkAllowance(game.level, game.undosUsed, 'UNDO_LIMIT_REACHED');

      final moves = [...game.moves];
      var removedOwnMove = false;
      while (moves.isNotEmpty && !removedOwnMove) {
        final side = moves.length.isOdd ? ChessSide.red : ChessSide.black;
        removedOwnMove = side == game.playerColor;
        moves.removeLast();
      }
      if (!removedOwnMove) {
        throw const ApiException(
          statusCode: 409,
          code: 'NOTHING_TO_UNDO',
          message: 'Chưa có nước nào để đi lại.',
        );
      }
      game = _spendTime(game).copyWith(
        moves: moves,
        undosUsed: game.undosUsed + 1,
      );
      await repository.upsert(game);
      return view(game);
    });
  }

  /// MC-133. The best move for the player, without playing it.
  Future<Map<String, dynamic>> hint({
    required String userId,
    required String gameId,
  }) {
    return _userLock.synchronized(userId, () async {
      var game = await _settle(await _require(userId, gameId));
      _requireActive(game);
      _checkAllowance(game.level, game.hintsUsed, 'HINT_LIMIT_REACHED');

      final suggestion = await findMove(
        game.board.pieces,
        game.playerColor,
        BotLevel.hard,
        hintThinking,
      );
      if (suggestion == null) {
        throw _notActive();
      }
      game = game.copyWith(
        hintsUsed: game.hintsUsed + 1,
        updatedAt: _clock(),
      );
      await repository.upsert(game);
      return {
        'from': suggestion.from.toJson(),
        'to': suggestion.to.toJson(),
        'assisted': true,
        'undosRemaining': _remaining(game.level, game.undosUsed),
        'hintsRemaining': _remaining(game.level, game.hintsUsed),
      };
    });
  }

  /// MC-134. Finished games of the caller, per level.
  Future<Map<String, dynamic>> stats(String userId) async {
    final games = (await repository.findByUser(userId))
        .where((game) => game.status == BotGameStatus.finished);
    return {
      'levels': {
        for (final level in BotLevel.values)
          level.name: _statsOf(
            games.where((game) => game.level == level).toList(),
          ),
      },
    };
  }

  /// Ends running games whose player ran out of time without moving.
  Future<void> expireClocks() async {
    for (final candidate in await repository.findActive()) {
      await _userLock.synchronized(candidate.userId, () async {
        final game = await repository.findById(candidate.id);
        if (game != null) {
          await _settle(game);
        }
      });
    }
  }

  Map<String, dynamic> view(BotGameModel game, {ChessMove? botMove}) {
    final board = game.board;
    final now = _clock();
    int shown(ChessSide side) {
      final base = game.remainingMs(side);
      final started = game.turnStartedAt;
      if (game.untimed ||
          game.status != BotGameStatus.active ||
          game.activeTurn != side ||
          started == null) {
        return base;
      }
      final left = base - now.difference(started).inMilliseconds;
      return left < 0 ? 0 : left;
    }

    return {
      'id': game.id,
      'opponent': 'bot',
      'level': game.level.name,
      'playerColor': game.playerColor.value,
      'status': game.status.name,
      'activeTurn': game.activeTurn.value,
      'moveCount': game.moves.length,
      'moves': game.moves.map((move) => move.toJson()).toList(),
      'board': board.toSnapshotJson(),
      'botMove': botMove?.toJson(),
      'isCheck': checkEvaluator.isInCheck(board, game.activeTurn),
      'untimed': game.untimed,
      'clocks': {
        'redRemainingMs': shown(ChessSide.red),
        'blackRemainingMs': shown(ChessSide.black),
      },
      'winnerSide': game.winnerSide,
      'endReason': game.endReason,
      'result': _resultFor(game),
      'assisted': game.assisted,
      'undosRemaining': _remaining(game.level, game.undosUsed),
      'hintsRemaining': _remaining(game.level, game.hintsUsed),
    };
  }

  /// Lets the computer think and move. Its clock runs while it thinks.
  Future<(BotGameModel, ChessMove?)> _playBot(BotGameModel game) async {
    final side = game.activeTurn;
    final started = _clock();
    var waiting = game.copyWith(turnStartedAt: started, updatedAt: started);
    var budget = maxThinking;
    if (!waiting.untimed) {
      final half = Duration(milliseconds: waiting.remainingMs(side) ~/ 2);
      if (half < budget) {
        budget = half;
      }
    }
    final move =
        await findMove(waiting.board.pieces, side, waiting.level, budget);
    waiting = await _settle(waiting);
    if (waiting.status != BotGameStatus.active) {
      return (waiting, null);
    }
    if (move == null) {
      final finished = await _finish(
        waiting,
        side.opposite,
        MatchEndReason.noLegalMoves,
      );
      return (finished, null);
    }
    return (await _apply(_spendTime(waiting), move), move);
  }

  /// Adds a move and ends the game if it decides it.
  Future<BotGameModel> _apply(BotGameModel game, ChessMove move) async {
    final mover = game.activeTurn;
    final now = _clock();
    var next = game.copyWith(
      moves: [...game.moves, move],
      turnStartedAt: now,
      updatedAt: now,
    );
    final evaluation =
        checkEvaluator.evaluate(next.board, mover.opposite, validator);
    if (evaluation.isCheckmate) {
      return _finish(
        next,
        mover,
        evaluation.isCheck
            ? MatchEndReason.checkmate
            : MatchEndReason.noLegalMoves,
      );
    }
    final positions = next.positions;
    if (positions.where((key) => key == positions.last).length >= 3) {
      return _finish(next, null, MatchEndReason.repetition);
    }
    await repository.upsert(next);
    return next;
  }

  /// Takes the time used on this turn off the mover's clock.
  BotGameModel _spendTime(BotGameModel game) {
    final now = _clock();
    final started = game.turnStartedAt;
    if (game.untimed || started == null) {
      return game.copyWith(turnStartedAt: now, updatedAt: now);
    }
    final side = game.activeTurn;
    final left = game.remainingMs(side) - now.difference(started).inMilliseconds;
    final remaining = left < 0 ? 0 : left;
    return game.copyWith(
      redRemainingMs: side == ChessSide.red ? remaining : null,
      blackRemainingMs: side == ChessSide.black ? remaining : null,
      turnStartedAt: now,
      updatedAt: now,
    );
  }

  /// MC-77: a side whose time is used up loses.
  Future<BotGameModel> _settle(BotGameModel game) async {
    final started = game.turnStartedAt;
    if (game.untimed ||
        game.status != BotGameStatus.active ||
        started == null ||
        _clock().difference(started).inMilliseconds <
            game.remainingMs(game.activeTurn)) {
      return game;
    }
    return _finish(
      _spendTime(game),
      game.activeTurn.opposite,
      MatchEndReason.timeout,
    );
  }

  Future<BotGameModel> _finish(
    BotGameModel game,
    ChessSide? winner,
    MatchEndReason reason,
  ) async {
    final finished = game.copyWith(
      status: BotGameStatus.finished,
      winnerSide: winner?.value,
      endReason: reason.value,
      clearTurnStartedAt: true,
      updatedAt: _clock(),
    );
    await repository.upsert(finished);
    return finished;
  }

  Map<String, dynamic> _statsOf(List<BotGameModel> games) {
    final wins =
        games.where((g) => g.winnerSide == g.playerColor.value).length;
    final draws = games.where((g) => g.winnerSide == null).length;
    return {
      'games': games.length,
      'wins': wins,
      'losses': games.length - wins - draws,
      'draws': draws,
      'winRate': games.isEmpty ? 0 : wins / games.length,
      'assisted': games.where((g) => g.assisted).length,
    };
  }

  String? _resultFor(BotGameModel game) {
    if (game.status != BotGameStatus.finished) {
      return null;
    }
    final winner = game.winnerSide;
    if (winner == null) {
      return 'draw';
    }
    return winner == game.playerColor.value ? 'win' : 'loss';
  }

  static int? _remaining(BotLevel level, int used) {
    final allowance = allowanceFor(level);
    if (allowance == null) {
      return null;
    }
    return used >= allowance ? 0 : allowance - used;
  }

  static void _checkAllowance(BotLevel level, int used, String code) {
    if (_remaining(level, used) == 0) {
      throw ApiException(
        statusCode: 409,
        code: code,
        message: 'Bạn đã hết lượt trợ giúp ở mức này.',
      );
    }
  }

  Future<List<BotGameModel>> _unfinishedOf(String userId) async {
    return (await repository.findByUser(userId))
        .where((game) => game.status != BotGameStatus.finished)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Future<BotGameModel> _require(String userId, String gameId) async {
    final game = await repository.findById(gameId);
    if (game == null || game.userId != userId) {
      throw _notFound();
    }
    return game;
  }

  static void _requireActive(BotGameModel game) {
    if (game.status != BotGameStatus.active) {
      throw _notActive();
    }
  }

  static ApiException _notFound() => const ApiException(
        statusCode: 404,
        code: 'BOT_GAME_NOT_FOUND',
        message: 'Không tìm thấy ván đấu với máy.',
      );

  static ApiException _notActive() => const ApiException(
        statusCode: 409,
        code: 'GAME_NOT_ACTIVE',
        message: 'Ván không ở trạng thái đang chơi.',
      );
}
