import '../cache/room_board_cache.dart';
import '../cache/room_game_state.dart';
import '../engine/check_evaluator.dart';
import '../engine/move_validator.dart';
import '../engine/xiangqi_board.dart';
import '../models/api_error.dart';
import '../models/chess_models.dart';
import '../models/room_member_model.dart';
import '../repositories/interfaces.dart';

class BoardService {
  final RoomBoardCache roomBoardCache;
  final RoomRepository roomRepository;
  final RoomMemberRepository roomMemberRepository;
  final MoveValidator moveValidator;
  final CheckEvaluator checkEvaluator;
  final DateTime Function() _clock;

  BoardService({
    required this.roomBoardCache,
    required this.roomRepository,
    required this.roomMemberRepository,
    required this.moveValidator,
    required this.checkEvaluator,
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  String? normalizeRoomId(String? rawRoomId) {
    if (rawRoomId == null) {
      return null;
    }
    final trimmed = rawRoomId.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') {
      return null;
    }
    return trimmed;
  }

  Future<Map<String, dynamic>> getBoard({String? roomId}) async {
    final normalizedId = normalizeRoomId(roomId);
    if (normalizedId == null) {
      final board = XiangqiBoard.initial();
      return {
        'roomId': null,
        'source': 'default',
        'status': 'initial',
        'activeTurn': ChessSide.red.value,
        'moveCount': 0,
        'clocks': null,
        ...board.toSnapshotJson(),
      };
    }

    final cached = roomBoardCache.get(normalizedId);
    if (cached != null) {
      return _formatRoomBoardResponse(cached, source: 'cache');
    }

    final room = await roomRepository.findById(normalizedId);
    if (room == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ROOM_NOT_FOUND',
        message: 'Room does not exist.',
      );
    }

    final members = await roomMemberRepository.findByRoomId(room.id);
    final players = <ChessSide, PlayerConnectionInfo>{};
    for (final member in members) {
      if (member.role == RoomMemberRole.red) {
        players[ChessSide.red] = PlayerConnectionInfo(
          userId: member.userId,
          side: ChessSide.red,
          isConnected: member.connectionStatus == ConnectionStatus.connected,
          disconnectedAt: member.disconnectedAt,
        );
      } else if (member.role == RoomMemberRole.black) {
        players[ChessSide.black] = PlayerConnectionInfo(
          userId: member.userId,
          side: ChessSide.black,
          isConnected: member.connectionStatus == ConnectionStatus.connected,
          disconnectedAt: member.disconnectedAt,
        );
      }
    }

    final initialized = await roomBoardCache.atomicUpdate(room.id, (current) {
      if (current != null) {
        return current;
      }
      return RoomGameState.initial(
        roomId: room.id,
        initialTimeMs: room.timeControlSeconds * 1000,
        incrementMs: room.incrementSeconds * 1000,
        status: room.status.value,
        players: players,
        now: _clock(),
      );
    });

    return _formatRoomBoardResponse(
      initialized,
      source: 'initialized_from_room',
    );
  }

  MoveValidationResult validateCachedRoomMove(String roomId, ChessMove move) {
    final state = roomBoardCache.get(roomId);
    if (state == null) {
      return MoveValidationResult.invalid(
        reasonCode: 'ROOM_NOT_CACHED',
        message: 'Board state is not loaded in room cache.',
      );
    }
    return moveValidator.validateMove(
      state.board,
      move,
      activeTurn: state.activeTurn,
    );
  }

  List<BoardPosition> getCachedRoomLegalMoves(
    String roomId,
    int row,
    int col,
  ) {
    final state = roomBoardCache.get(roomId);
    if (state == null) {
      return const [];
    }
    return moveValidator.getLegalMoves(
      state.board,
      row,
      col,
      activeTurn: state.activeTurn,
    );
  }

  Map<String, dynamic> _formatRoomBoardResponse(
    RoomGameState state, {
    required String source,
  }) {
    final now = _clock();
    return {
      'roomId': state.roomId,
      'matchId': state.matchId,
      'source': source,
      'status': state.status,
      'activeTurn': state.activeTurn.value,
      'moveCount': state.moveCount,
      'clocks': {
        'redRemainingMs': state.currentRemainingMs(ChessSide.red, now),
        'blackRemainingMs': state.currentRemainingMs(ChessSide.black, now),
        'incrementMs': state.incrementMs,
      },
      ...state.board.toSnapshotJson(),
    };
  }
}
