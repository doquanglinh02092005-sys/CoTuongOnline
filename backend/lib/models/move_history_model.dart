import 'chess_models.dart';

class MoveHistoryModel {
  final String id;
  final String matchId;
  final String roomId;
  final int moveNumber;
  final ChessSide turnSide;
  final String pieceType;
  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;
  final Map<String, dynamic>? capturedPiece;
  final bool isCheck;
  final bool isCheckmate;
  final int redRemainingMs;
  final int blackRemainingMs;
  final int elapsedMoveMs;
  final Map<String, dynamic> boardSnapshot;
  final DateTime createdAt;

  const MoveHistoryModel({
    required this.id,
    required this.matchId,
    required this.roomId,
    required this.moveNumber,
    required this.turnSide,
    required this.pieceType,
    required this.fromRow,
    required this.fromCol,
    required this.toRow,
    required this.toCol,
    required this.isCheck,
    required this.isCheckmate,
    required this.redRemainingMs,
    required this.blackRemainingMs,
    required this.elapsedMoveMs,
    required this.boardSnapshot,
    required this.createdAt,
    this.capturedPiece,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'matchId': matchId,
      'roomId': roomId,
      'moveNumber': moveNumber,
      'turnSide': turnSide.value,
      'pieceType': pieceType,
      'fromRow': fromRow,
      'fromCol': fromCol,
      'toRow': toRow,
      'toCol': toCol,
      'capturedPiece': capturedPiece,
      'isCheck': isCheck,
      'isCheckmate': isCheckmate,
      'redRemainingMs': redRemainingMs,
      'blackRemainingMs': blackRemainingMs,
      'elapsedMoveMs': elapsedMoveMs,
      'boardSnapshot': boardSnapshot,
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }
}
