import 'package:uuid/uuid.dart';

import '../engine/xiangqi_board.dart';
import '../models/chess_models.dart';
import '../models/match_history_model.dart';
import '../models/move_history_model.dart';
import '../repositories/interfaces.dart';

class MatchHistoryService {
  final MatchHistoryRepository matchHistoryRepository;
  final MoveHistoryRepository moveHistoryRepository;
  final Uuid _uuid;
  final DateTime Function() _clock;

  MatchHistoryService({
    required this.matchHistoryRepository,
    required this.moveHistoryRepository,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  Future<MatchHistoryModel> startMatch({
    required String roomId,
    required String redPlayerId,
    required String blackPlayerId,
    required int initialTimeMs,
  }) {
    return matchHistoryRepository.create(
      MatchHistoryModel(
        id: _uuid.v4(),
        roomId: roomId,
        redPlayerId: redPlayerId,
        blackPlayerId: blackPlayerId,
        initialTimeMs: initialTimeMs,
        result: MatchResult.ongoing,
        startedAt: _clock(),
      ),
    );
  }

  Future<MoveHistoryModel> recordMove({
    required String matchId,
    required String roomId,
    required int moveNumber,
    required ChessSide turnSide,
    required String pieceType,
    required ChessMove move,
    required BoardPiece? capturedPiece,
    required bool isCheck,
    required bool isCheckmate,
    required int redRemainingMs,
    required int blackRemainingMs,
    required int elapsedMoveMs,
    required XiangqiBoard boardAfterMove,
  }) {
    return moveHistoryRepository.create(
      MoveHistoryModel(
        id: _uuid.v4(),
        matchId: matchId,
        roomId: roomId,
        moveNumber: moveNumber,
        turnSide: turnSide,
        pieceType: pieceType,
        fromRow: move.fromRow,
        fromCol: move.fromCol,
        toRow: move.toRow,
        toCol: move.toCol,
        capturedPiece: capturedPiece?.toJson(),
        isCheck: isCheck,
        isCheckmate: isCheckmate,
        redRemainingMs: redRemainingMs,
        blackRemainingMs: blackRemainingMs,
        elapsedMoveMs: elapsedMoveMs,
        boardSnapshot: boardAfterMove.toSnapshotJson(),
        createdAt: _clock(),
      ),
    );
  }

  Future<void> finalizeMatch({
    required String matchId,
    required ChessSide? winnerSide,
    required MatchEndReason endReason,
    int moveCount = 0,
  }) {
    final result = switch (winnerSide) {
      ChessSide.red => MatchResult.redWin,
      ChessSide.black => MatchResult.blackWin,
      null => MatchResult.draw,
    };
    return matchHistoryRepository.finalizeMatch(
      matchId,
      result: result,
      endReason: endReason,
      endedAt: _clock(),
      moveCount: moveCount,
    );
  }

  Future<List<MoveHistoryModel>> getMovesByMatchId(String matchId) {
    return moveHistoryRepository.findByMatchId(matchId);
  }
}
