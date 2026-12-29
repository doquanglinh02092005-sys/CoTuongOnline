import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../middlewares/auth_middleware.dart';
import '../middlewares/json_response.dart';
import '../models/api_error.dart';
import '../services/avatar_service.dart';
import '../services/profile_service.dart';

class UsersController {
  final ProfileService profileService;

  const UsersController(this.profileService);

  Router get router {
    final router = Router();
    router.get('/me', _get);
    router.put('/me', _update);
    router.put('/me/avatar', _uploadAvatar);
    router.delete('/me/avatar', _removeAvatar);
    return router;
  }

  Future<Response> _get(Request request) async {
    final user = requireAuthenticatedUser(request);
    return jsonOk(await profileService.getProfile(user.userId));
  }

  Future<Response> _update(Request request) async {
    final user = requireAuthenticatedUser(request);
    final body = await readJsonBody(request);
    return jsonOk(await profileService.updateProfile(user.userId, body));
  }

  Future<Response> _uploadAvatar(Request request) async {
    final user = requireAuthenticatedUser(request);
    final body = await readJsonBody(request);
    final encoded = (body['avatar'] ?? '').toString();
    return jsonOk(await profileService.uploadAvatar(user.userId, encoded));
  }

  Future<Response> _removeAvatar(Request request) async {
    final user = requireAuthenticatedUser(request);
    return jsonOk(await profileService.removeAvatar(user.userId));
  }
}

/// Public image route for avatars.
class AvatarController {
  final AvatarService avatarService;

  const AvatarController(this.avatarService);

  Router get router {
    final router = Router();
    router.get('/<fileName>', _load);
    return router;
  }

  Future<Response> _load(Request request, String fileName) async {
    final image = await avatarService.load(fileName);
    if (image == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'NOT_FOUND',
        message: 'Không tìm thấy ảnh.',
      );
    }
    return Response.ok(
      image.bytes,
      headers: {
        'content-type': image.contentType,
        'x-content-type-options': 'nosniff',
      },
    );
  }
}
