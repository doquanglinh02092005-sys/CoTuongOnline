import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/services/auth_api.dart';
import 'package:co_tuong/services/auth_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CountingApi extends DemoAuthApi {
  int refreshes = 0;
  ApiException? fail;

  CountingApi(super.server);

  @override
  Future<AuthTokens> refresh(String refreshToken) {
    refreshes++;
    if (fail != null) return Future.error(fail!);
    return super.refresh(refreshToken);
  }
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('sai mật khẩu báo lỗi, đúng thì giữ phiên qua F5', () async {
    final server = DemoServer();
    final auth = AuthSession(DemoAuthApi(server), prefs);
    await expectLater(
      auth.login('linh', 'saimatkhau', remember: false),
      throwsA(isA<ApiException>()),
    );
    expect(auth.isLoggedIn, isFalse);

    await auth.login('linh', '123456', remember: false);
    auth.dispose();

    final reloaded = AuthSession(DemoAuthApi(server), prefs);
    await reloaded.restore();
    expect(reloaded.user?.username, 'linh');
    await reloaded.logout();

    final after = AuthSession(DemoAuthApi(server), prefs);
    await after.restore();
    expect(after.isLoggedIn, isFalse);
  });

  test('token sắp hết hạn được làm mới đúng một lần', () async {
    final api = CountingApi(
      DemoServer(accessTokenLife: const Duration(seconds: 20)),
    );
    final auth = AuthSession(api, prefs);
    await auth.login('linh', '123456', remember: true);
    final tokens = await Future.wait([
      auth.validAccessToken(),
      auth.validAccessToken(),
      auth.validAccessToken(),
    ]);
    expect(api.refreshes, 1);
    expect(tokens.toSet(), hasLength(1));
    auth.dispose();
  });

  test('refresh bị từ chối thì đăng xuất, mất mạng thì giữ phiên', () async {
    final api = CountingApi(
      DemoServer(accessTokenLife: const Duration(seconds: 20)),
    );
    final auth = AuthSession(api, prefs);
    await auth.login('linh', '123456', remember: true);

    api.fail = const ApiException(0, 'mất mạng');
    await expectLater(auth.validAccessToken(), throwsA(isA<ApiException>()));
    expect(auth.isLoggedIn, isTrue);

    api.fail = const ApiException(401, 'hết hạn');
    await expectLater(auth.validAccessToken(), throwsA(isA<ApiException>()));
    expect(auth.isLoggedIn, isFalse);
    expect(auth.expiredMessage, isNotNull);
    auth.dispose();
  });
}
