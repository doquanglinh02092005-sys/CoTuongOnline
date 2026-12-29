import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../middlewares/auth_middleware.dart';
import '../middlewares/json_response.dart';
import '../models/api_error.dart';
import '../models/chess_models.dart';
import '../models/saved_game_model.dart';
import '../services/bot_game_service.dart';
import '../services/match_action_service.dart';

/// Saved and finished games, under /api/saved-games.
class SavedGameController {
  final MatchActionService matchActions;

  const SavedGameController(this.matchActions);

  Router get router {
    final router = Router();
    router.get('/', _list);
    router.get('/<gameId>', _detail);
    router.delete('/<gameId>', _delete);
    return router;
  }

  String _userId(Request request) => requireAuthenticatedUser(request).userId;

  Future<Response> _list(Request request) async {
    final status = request.url.queryParameters['status'];
    return jsonOk({
      'games': await matchActions.listGames(
        _userId(request),
        status: SavedGameStatus.values
            .where((value) => value.name == status)
            .firstOrNull,
      ),
    });
  }

  Future<Response> _detail(Request request, String gameId) async {
    return jsonOk(await matchActions.gameDetail(_userId(request), gameId));
  }

  Future<Response> _delete(Request request, String gameId) async {
    await matchActions.deleteGame(_userId(request), gameId);
    return jsonOk({'success': true});
  }
}

/// Games against the computer, under /api/bot-games.
class BotGameController {
  final BotGameService botGames;

  const BotGameController(this.botGames);

  Router get router {
    final router = Router();
    router.post('/', _create);
    router.get('/current', _current);
    router.get('/stats', _stats);
    router.get('/<gameId>', _get);
    router.post('/<gameId>/moves', _move);
    router.post('/<gameId>/<action>', _action);
    return router;
  }

  String _userId(Request request) => requireAuthenticatedUser(request).userId;

  Future<Response> _create(Request request) async {
    final userId = _userId(request);
    final body = await readJsonBody(request);
    final minutes =
        body.containsKey('timeMinutes') ? body['timeMinutes'] : 10;
    return jsonCreated(
      await botGames.create(
        userId: userId,
        level: (body['level'] ?? '').toString(),
        color: (body['color'] ?? 'red').toString(),
        timeMinutes: minutes is int ? minutes : null,
        discardExisting: body['discardExisting'] == true,
      ),
    );
  }

  Future<Response> _current(Request request) async {
    return jsonOk(await botGames.current(_userId(request)));
  }

  Future<Response> _stats(Request request) async {
    return jsonOk(await botGames.stats(_userId(request)));
  }

  Future<Response> _get(Request request, String gameId) async {
    return jsonOk(
      await botGames.get(userId: _userId(request), gameId: gameId),
    );
  }

  Future<Response> _move(Request request, String gameId) async {
    final userId = _userId(request);
    final body = await readJsonBody(request);
    int read(String key) {
      final value = body[key];
      if (value is! int) {
        throw ApiException(
          statusCode: 400,
          code: 'VALIDATION_ERROR',
          message: '$key phải là số nguyên.',
        );
      }
      return value;
    }

    return jsonOk(
      await botGames.move(
        userId: userId,
        gameId: gameId,
        move: ChessMove(
          fromRow: read('fromRow'),
          fromCol: read('fromCol'),
          toRow: read('toRow'),
          toCol: read('toCol'),
        ),
      ),
    );
  }

  Future<Response> _action(
    Request request,
    String gameId,
    String action,
  ) async {
    final userId = _userId(request);
    final run = switch (action) {
      'pause' => botGames.pause,
      'resume' => botGames.resume,
      'resign' => botGames.resign,
      'undo' => botGames.undo,
      'hint' => botGames.hint,
      _ => throw const ApiException(
          statusCode: 404,
          code: 'NOT_FOUND',
          message: 'Unknown action.',
        ),
    };
    return jsonOk(await run(userId: userId, gameId: gameId));
  }
}
