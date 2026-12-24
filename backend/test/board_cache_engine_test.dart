import 'dart:convert';

import 'package:co_tuong_backend/cache/room_board_cache.dart';
import 'package:co_tuong_backend/cache/room_game_state.dart';
import 'package:co_tuong_backend/controllers/board_controller.dart';
import 'package:co_tuong_backend/engine/check_evaluator.dart';
import 'package:co_tuong_backend/engine/move_validator.dart';
import 'package:co_tuong_backend/engine/piece_move_rule.dart';
import 'package:co_tuong_backend/engine/piece_rule_registry.dart';
import 'package:co_tuong_backend/engine/xiangqi_board.dart';
import 'package:co_tuong_backend/middlewares/error_middleware.dart';
import 'package:co_tuong_backend/models/chess_models.dart';
import 'package:co_tuong_backend/models/room_model.dart';
import 'package:co_tuong_backend/services/board_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

class _TestOrthogonalChariotRule implements PieceMoveRule {
  const _TestOrthogonalChariotRule();

  @override
  PieceType get pieceType => PieceType.chariot;

  @override
  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  ) {
    final targets = <BoardPosition>[];
    const dirs = [
      [-1, 0],
      [1, 0],
      [0, -1],
      [0, 1],
    ];
    for (final dir in dirs) {
      var r = piece.row + dir[0];
      var c = piece.col + dir[1];
      while (XiangqiBoard.isWithinBounds(r, c)) {
        final occupant = board.pieceAt(r, c);
        if (occupant == null) {
          targets.add(BoardPosition(r, c));
        } else {
          if (occupant.side != piece.side) {
            targets.add(BoardPosition(r, c));
          }
          break;
        }
        r += dir[0];
        c += dir[1];
      }
    }
    return targets;
  }

  @override
  bool canAttackSquare(
    XiangqiBoard board,
    BoardPiece piece,
    BoardPosition target,
  ) {
    return getPseudoLegalTargets(board, piece).contains(target);
  }
}

void main() {
  group('MC 12 & MC 16 - Board API & RoomBoardCache', () {
    late FakeClock clock;
    late RoomBoardCache cache;
    late InMemoryRoomRepository roomRepo;
    late InMemoryRoomMemberRepository memberRepo;
    late BoardService boardService;
    late Handler boardHandler;

    setUp(() {
      clock = FakeClock(DateTime.utc(2026, 12, 17, 10, 0, 0));
      cache = RoomBoardCache(
        idleTtl: const Duration(minutes: 10),
        clock: clock.call,
      );
      roomRepo = InMemoryRoomRepository();
      memberRepo = InMemoryRoomMemberRepository();
      final registry = PieceRuleRegistry.assignedDefaults();
      final evaluator = CheckEvaluator(registry);
      final validator = MoveValidator(
        registry: registry,
        checkEvaluator: evaluator,
      );
      boardService = BoardService(
        roomBoardCache: cache,
        roomRepository: roomRepo,
        roomMemberRepository: memberRepo,
        moveValidator: validator,
        checkEvaluator: evaluator,
        clock: clock.call,
      );
      boardHandler = const Pipeline()
          .addMiddleware(jsonErrorMiddleware())
          .addHandler(BoardController(boardService).router.call);
    });

    test('returns default 10x9 board with 32 FE-aligned pieces when roomId is null/empty/"null"', () async {
      for (final uri in [
        'http://localhost/',
        'http://localhost/?roomId=',
        'http://localhost/?roomId=null',
        'http://localhost/null',
      ]) {
        final res = await boardHandler(Request('GET', Uri.parse(uri)));
        expect(res.statusCode, 200);
        final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
        expect(body['roomId'], isNull);
        expect(body['source'], 'default');
        expect(body['rows'], 10);
        expect(body['cols'], 9);
        expect(body['pieceCount'], 32);

        final matrix = body['matrix'] as List<dynamic>;
        expect(matrix.length, 10);
        expect((matrix[0] as List<dynamic>).length, 9);

        final blackGeneral =
            (matrix[0] as List<dynamic>)[4] as Map<String, dynamic>;
        expect(blackGeneral['name'], '將');
        expect(blackGeneral['isRed'], false);

        final redGeneral =
            (matrix[9] as List<dynamic>)[4] as Map<String, dynamic>;
        expect(redGeneral['name'], '帥');
        expect(redGeneral['isRed'], true);
      }
    });

    test('initializes and caches existing DB room, serves subsequent reads from cache, and 404s unknown room', () async {
      roomRepo.seed(
        RoomModel(
          id: 'room-100',
          roomCode: '123456',
          hostUserId: 'user-1',
          status: RoomStatus.waiting,
          timeControlSeconds: 600,
          createdAt: clock.current,
        ),
      );

      final firstRes = await boardHandler(
        Request('GET', Uri.parse('http://localhost/room-100')),
      );
      expect(firstRes.statusCode, 200);
      final firstBody =
          jsonDecode(await firstRes.readAsString()) as Map<String, dynamic>;
      expect(firstBody['source'], 'initialized_from_room');
      expect(cache.contains('room-100'), isTrue);

      final secondRes = await boardHandler(
        Request('GET', Uri.parse('http://localhost/room-100')),
      );
      expect(secondRes.statusCode, 200);
      final secondBody =
          jsonDecode(await secondRes.readAsString()) as Map<String, dynamic>;
      expect(secondBody['source'], 'cache');

      final missingRes = await boardHandler(
        Request('GET', Uri.parse('http://localhost/room-unknown')),
      );
      expect(missingRes.statusCode, 404);
    });

    test('serializes atomic cache updates and evicts idle non-playing rooms', () async {
      cache.set(
        'room-a',
        RoomGameState.initial(
          roomId: 'room-a',
          initialTimeMs: 600000,
          status: 'waiting',
          now: clock.current,
        ),
      );
      cache.set(
        'room-playing',
        RoomGameState.initial(
          roomId: 'room-playing',
          initialTimeMs: 600000,
          status: 'playing',
          now: clock.current,
        ),
      );

      await Future.wait([
        cache.atomicUpdate('room-a', (state) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return state!.copyWith(moveCount: state.moveCount + 1);
        }),
        cache.atomicUpdate('room-a', (state) async {
          return state!.copyWith(moveCount: state.moveCount + 1);
        }),
      ]);
      expect(cache.get('room-a')!.moveCount, 2);

      clock.advance(const Duration(minutes: 11));
      expect(cache.evictExpired(), 1);
      expect(cache.get('room-a'), isNull);
      expect(cache.get('room-playing'), isNotNull);
    });
  });

  group('MC 17, MC 21, MC 75, MC 76 - Xiangqi Move Rules, Validation & Check/Checkmate', () {
    late PieceRuleRegistry registry;
    late CheckEvaluator evaluator;
    late MoveValidator validator;

    setUp(() {
      registry = PieceRuleRegistry.assignedDefaults();
      evaluator = CheckEvaluator(registry);
      validator = MoveValidator(registry: registry, checkEvaluator: evaluator);
    });

    test('default registry registers ONLY General and Advisor', () {
      expect(
        registry.registeredTypes,
        equals({PieceType.general, PieceType.advisor}),
      );

      final initial = XiangqiBoard.initial();
      final chariotAttempt = validator.validateMove(
        initial,
        const ChessMove(fromRow: 9, fromCol: 0, toRow: 8, toCol: 0),
        activeTurn: ChessSide.red,
      );
      expect(chariotAttempt.isValid, isFalse);
      expect(chariotAttempt.reasonCode, 'PIECE_RULE_NOT_REGISTERED');
    });

    test('MC 17 - General moves 1 step orthogonal inside own 3x3 palace only', () {
      final board = XiangqiBoard.fromPieces(const [
        BoardPiece(type: PieceType.general, side: ChessSide.black, row: 0, col: 3),
        BoardPiece(type: PieceType.general, side: ChessSide.red, row: 8, col: 4),
        BoardPiece(type: PieceType.soldier, side: ChessSide.black, row: 7, col: 4),
      ]);

      final legalCapture = validator.validateMove(
        board,
        const ChessMove(fromRow: 8, fromCol: 4, toRow: 7, toCol: 4),
        activeTurn: ChessSide.red,
      );
      expect(legalCapture.isValid, isTrue);
      expect(legalCapture.capturedPiece?.type, PieceType.soldier);

      final illegalDiagonal = validator.validateMove(
        board,
        const ChessMove(fromRow: 8, fromCol: 4, toRow: 7, toCol: 5),
        activeTurn: ChessSide.red,
      );
      expect(illegalDiagonal.isValid, isFalse);
      expect(illegalDiagonal.reasonCode, 'ILLEGAL_PIECE_MOVE');

      final boardAtPalaceEdge = XiangqiBoard.fromPieces(const [
        BoardPiece(type: PieceType.general, side: ChessSide.black, row: 0, col: 4),
        BoardPiece(type: PieceType.general, side: ChessSide.red, row: 7, col: 3),
      ]);
      final exitPalace = validator.validateMove(
        boardAtPalaceEdge,
        const ChessMove(fromRow: 7, fromCol: 3, toRow: 6, toCol: 3),
        activeTurn: ChessSide.red,
      );
      expect(exitPalace.isValid, isFalse);
      expect(exitPalace.reasonCode, 'ILLEGAL_PIECE_MOVE');
    });

    test('MC 21 - Advisor moves 1 step diagonal restricted to the 5 palace intersections', () {
      final board = XiangqiBoard.fromPieces(const [
        BoardPiece(type: PieceType.general, side: ChessSide.black, row: 0, col: 5),
        BoardPiece(type: PieceType.general, side: ChessSide.red, row: 9, col: 4),
        BoardPiece(type: PieceType.advisor, side: ChessSide.red, row: 9, col: 3),
        BoardPiece(type: PieceType.soldier, side: ChessSide.black, row: 8, col: 4),
      ]);

      final legalMoves = validator.getLegalMoves(
        board,
        9,
        3,
        activeTurn: ChessSide.red,
      );
      expect(legalMoves, equals([const BoardPosition(8, 4)]));

      final orthogonalInvalid = validator.validateMove(
        board,
        const ChessMove(fromRow: 9, fromCol: 3, toRow: 8, toCol: 3),
        activeTurn: ChessSide.red,
      );
      expect(orthogonalInvalid.isValid, isFalse);
      expect(orthogonalInvalid.reasonCode, 'ILLEGAL_PIECE_MOVE');

      final centerBoard = XiangqiBoard.fromPieces(const [
        BoardPiece(type: PieceType.general, side: ChessSide.black, row: 0, col: 4),
        BoardPiece(type: PieceType.general, side: ChessSide.red, row: 9, col: 5),
        BoardPiece(type: PieceType.advisor, side: ChessSide.red, row: 8, col: 4),
      ]);
      final centerMoves = validator.getLegalMoves(
        centerBoard,
        8,
        4,
        activeTurn: ChessSide.red,
      );
      expect(
        centerMoves.toSet(),
        equals({
          const BoardPosition(7, 3),
          const BoardPosition(7, 5),
          const BoardPosition(9, 3),
          const BoardPosition(9, 5),
        }..remove(const BoardPosition(9, 5))),
      );
    });

    test('MC 75 - blocks Flying General violation when moving General or Advisor', () {
      final board = XiangqiBoard.fromPieces(const [
        BoardPiece(type: PieceType.general, side: ChessSide.black, row: 0, col: 4),
        BoardPiece(type: PieceType.advisor, side: ChessSide.red, row: 8, col: 4),
        BoardPiece(type: PieceType.general, side: ChessSide.red, row: 9, col: 4),
      ]);

      final exposeViaAdvisor = validator.validateMove(
        board,
        const ChessMove(fromRow: 8, fromCol: 4, toRow: 7, toCol: 3),
        activeTurn: ChessSide.red,
      );
      expect(exposeViaAdvisor.isValid, isFalse);
      expect(exposeViaAdvisor.reasonCode, 'FLYING_GENERAL');

      final sideBySideBoard = XiangqiBoard.fromPieces(const [
        BoardPiece(type: PieceType.general, side: ChessSide.black, row: 0, col: 4),
        BoardPiece(type: PieceType.general, side: ChessSide.red, row: 9, col: 3),
      ]);
      final stepIntoFacing = validator.validateMove(
        sideBySideBoard,
        const ChessMove(fromRow: 9, fromCol: 3, toRow: 9, toCol: 4),
        activeTurn: ChessSide.red,
      );
      expect(stepIntoFacing.isValid, isFalse);
      expect(stepIntoFacing.reasonCode, 'FLYING_GENERAL');
    });

    test('MC 75 & MC 76 - detects self-check, check, and checkmate via extensible registry', () {
      final extensibleRegistry = PieceRuleRegistry.assignedDefaults()
        ..register(const _TestOrthogonalChariotRule());
      final extEvaluator = CheckEvaluator(extensibleRegistry);
      final extValidator = MoveValidator(
        registry: extensibleRegistry,
        checkEvaluator: extEvaluator,
      );

      final pinnedBoard = XiangqiBoard.fromPieces(const [
        BoardPiece(type: PieceType.general, side: ChessSide.black, row: 0, col: 3),
        BoardPiece(type: PieceType.chariot, side: ChessSide.black, row: 5, col: 4),
        BoardPiece(type: PieceType.advisor, side: ChessSide.red, row: 8, col: 4),
        BoardPiece(type: PieceType.general, side: ChessSide.red, row: 9, col: 4),
      ]);
      final selfCheckMove = extValidator.validateMove(
        pinnedBoard,
        const ChessMove(fromRow: 8, fromCol: 4, toRow: 7, toCol: 5),
        activeTurn: ChessSide.red,
      );
      expect(selfCheckMove.isValid, isFalse);
      expect(selfCheckMove.reasonCode, 'SELF_CHECK');

      final checkmateBoard = XiangqiBoard.fromPieces(const [
        BoardPiece(type: PieceType.general, side: ChessSide.black, row: 0, col: 4),
        BoardPiece(type: PieceType.chariot, side: ChessSide.black, row: 9, col: 0),
        BoardPiece(type: PieceType.chariot, side: ChessSide.black, row: 8, col: 0),
        BoardPiece(type: PieceType.general, side: ChessSide.red, row: 9, col: 3),
      ]);
      final evaluation = extEvaluator.evaluate(
        checkmateBoard,
        ChessSide.red,
        extValidator,
      );
      expect(evaluation.isCheck, isTrue);
      expect(evaluation.isCheckmate, isTrue);
      expect(evaluation.checkingPieces.length, 1);
      expect(evaluation.winnerSide, ChessSide.black);
    });
  });
}
