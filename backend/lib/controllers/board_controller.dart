import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../middlewares/json_response.dart';
import '../services/board_service.dart';

class BoardController {
  final BoardService boardService;

  const BoardController(this.boardService);

  Router get router {
    final router = Router();
    router.get('/', _getBoard);
    router.get('/<roomId>', _getBoardByPath);
    return router;
  }

  Future<Response> _getBoard(Request request) async {
    final roomId = request.url.queryParameters['roomId'];
    final data = await boardService.getBoard(roomId: roomId);
    return jsonOk(data);
  }

  Future<Response> _getBoardByPath(Request request, String roomId) async {
    final data = await boardService.getBoard(roomId: roomId);
    return jsonOk(data);
  }
}
