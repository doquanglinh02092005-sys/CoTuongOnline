import 'dart:convert';

import 'package:co_tuong_backend/models/profile_model.dart';
import 'package:co_tuong_backend/models/user_model.dart';
import 'package:co_tuong_backend/services/smtp_otp_delivery_service.dart';
import 'package:co_tuong_backend/models/otp_model.dart';
import 'package:test/test.dart';

import 'feature_stack.dart';

void main() {
  late FeatureStack stack;

  setUp(() => stack = FeatureStack());
  tearDown(() => stack.dispose());

  Map<String, dynamic> form([Map<String, dynamic> changes = const {}]) => {
        'username': 'nguyenvana',
        'email': 'a@example.com',
        'password': 'Matkhau@123',
        'confirmPassword': 'Matkhau@123',
        'fullName': 'Nguyễn Văn A',
        'acceptedTerms': true,
        ...changes,
      };

  Future<ApiResult> register([Map<String, dynamic> changes = const {}]) =>
      stack.request('POST', '/api/auth/register', body: form(changes));

  Future<ApiResult> activate(String code) => stack.request(
        'POST',
        '/api/auth/activate',
        body: {'email': 'a@example.com', 'code': code},
      );

  Future<ApiResult> resend() => stack.request(
        'POST',
        '/api/auth/resend-otp',
        body: {'email': 'a@example.com'},
      );

  String wrongCode(String right) => right == '111111' ? '222222' : '111111';

  // A valid PNG signature followed by a few bytes.
  final png = base64Encode([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 1]);

  group('MC 7, MC 49, MC 50 - đăng ký', () {
    test('tạo tài khoản chưa kích hoạt, băm mật khẩu, gửi OTP', () async {
      final result = await register();

      expect(result.status, 201);
      final user = stack.users.store.values.single;
      expect(user.status, UserStatus.deactive);
      expect(user.passwordHash, isNot('Matkhau@123'));
      expect(stack.mail.deliveries.single.code, matches(r'^\d{6}$'));
      final profile = stack.profiles.storeByUserId[user.id]!;
      expect(profile.toJson()['avatarUrl'], ProfileModel.defaultAvatarUrl);
    });

    test('trả mọi trường sai trong một lần', () async {
      final result = await register({
        'username': 'a b',
        'email': 'sai',
        'password': 'yeu',
        'confirmPassword': 'khac',
        'fullName': ' ',
        'acceptedTerms': false,
      });

      expect(result.status, 400);
      expect(
        result.errorFields!.keys,
        containsAll([
          'username',
          'email',
          'password',
          'confirmPassword',
          'fullName',
          'acceptedTerms',
        ]),
      );
      expect(stack.users.store, isEmpty);
    });

    test('báo đúng trường bị trùng, không phân biệt hoa thường', () async {
      await register();

      final result = await register({
        'username': 'NguyenVanA',
        'email': 'b@example.com',
      });

      expect(result.status, 409);
      expect(result.errorFields!.keys, ['username']);
    });

    test('hai yêu cầu cùng tên gửi đồng thời chỉ tạo một tài khoản', () async {
      final results = await Future.wait([
        register(),
        register({'email': 'b@example.com'}),
      ]);

      expect(results.map((r) => r.status).toList()..sort(), [201, 409]);
      expect(stack.users.store, hasLength(1));
    });

    test('email nêu tên game, mã và thời hạn 5 phút', () {
      final content = OtpEmailContent.of(
        code: '012345',
        purpose: OtpPurpose.activation,
      );

      expect(content.subject, contains('CoTuongOnline'));
      expect(content.body, contains('012345'));
      expect(content.body, contains('5 phút'));
    });
  });

  group('MC 8, MC 51 - kích hoạt và gửi lại mã', () {
    test('đúng mã thì kích hoạt, kích hoạt lại bị báo lỗi', () async {
      await register();
      final code = stack.mail.deliveries.single.code;

      expect((await activate(code)).status, 200);
      expect(stack.users.store.values.single.status, UserStatus.active);
      expect((await activate(code)).errorCode, 'ALREADY_ACTIVATED');
      expect((await resend()).errorCode, 'ALREADY_ACTIVATED');
    });

    test('mã hết hạn sau 5 phút', () async {
      await register();
      stack.clock.advance(const Duration(minutes: 5, seconds: 1));

      final result = await activate(stack.mail.deliveries.single.code);

      expect(result.errorCode, 'OTP_EXPIRED');
    });

    test('sai 5 lần thì khóa, phải xin mã mới', () async {
      await register();
      final code = stack.mail.deliveries.single.code;
      for (var i = 0; i < 4; i++) {
        expect((await activate(wrongCode(code))).errorCode, 'OTP_INVALID');
      }

      expect(
        (await activate(wrongCode(code))).errorCode,
        'OTP_MAX_ATTEMPTS_EXCEEDED',
      );
      expect((await activate(code)).errorCode, 'OTP_MAX_ATTEMPTS_EXCEEDED');

      stack.clock.advance(const Duration(seconds: 60));
      expect((await resend()).status, 200);
      expect((await activate(stack.mail.deliveries.last.code)).status, 200);
    });

    test('gửi lại trước 60 giây bị từ chối, sau đó mã cũ hết hiệu lực',
        () async {
      await register();
      final first = stack.mail.deliveries.single.code;
      stack.clock.advance(const Duration(seconds: 20));

      final early = await resend();
      expect(early.status, 429);
      expect(
        (early.body['error'] as Map)['details']['retryAfterSeconds'],
        40,
      );

      stack.clock.advance(const Duration(seconds: 40));
      expect((await resend()).status, 200);
      final second = stack.mail.deliveries.last.code;
      if (first != second) {
        expect((await activate(first)).status, isNot(200));
      }
      expect((await activate(second)).status, 200);
    });
  });

  group('MC 52, MC 65, MC 66 - hồ sơ và ảnh đại diện', () {
    setUp(() {
      stack.addUser('an');
      stack.addUser('binh');
    });

    Future<ApiResult> me(String userId) =>
        stack.request('GET', '/api/users/me', userId: userId);

    Future<ApiResult> update(Map<String, dynamic> body) =>
        stack.request('PUT', '/api/users/me', userId: 'an', body: body);

    test('xem và cập nhật hồ sơ của chính mình', () async {
      final result = await update({
        'fullName': 'Trần An',
        'phone': '0901 234 567',
        'birthDate': '2000-02-29',
        'gender': 'male',
      });

      expect(result.status, 200);
      final profile = (await me('an')).body;
      expect(profile['fullName'], 'Trần An');
      expect(profile['email'], 'an@example.com');
      expect(profile['phone'], '0901234567');
      expect(profile['birthDate'], '2000-02-29');
      expect(profile['gender'], 'male');
      expect((await me('binh')).body['fullName'], 'binh_name');
    });

    test('từ chối dữ liệu sai và việc đổi tên đăng nhập, email', () async {
      final result = await update({
        'fullName': '',
        'phone': 'abc',
        'birthDate': '2030-01-01',
        'username': 'khac_ten',
        'email': 'khac@example.com',
      });

      expect(result.status, 400);
      expect(
        result.errorFields!.keys,
        containsAll(['fullName', 'phone', 'birthDate', 'username', 'email']),
      );
    });

    test('cần đăng nhập', () async {
      final result = await stack.request('GET', '/api/users/me');

      expect(result.status, 401);
    });

    test('tải ảnh, thay ảnh và xóa về ảnh mặc định', () async {
      Future<ApiResult> upload(String data) => stack.request(
            'PUT',
            '/api/users/me/avatar',
            userId: 'an',
            body: {'avatar': data},
          );

      final first = (await upload(png)).body['avatarUrl'] as String;
      expect(first, startsWith('/avatars/'));
      expect(first, endsWith('.png'));

      final second = (await upload(png)).body['avatarUrl'] as String;
      expect(second, isNot(first));
      expect(stack.avatars.files, hasLength(1));

      final removed = await stack.request(
        'DELETE',
        '/api/users/me/avatar',
        userId: 'an',
      );
      expect(removed.body['avatarUrl'], ProfileModel.defaultAvatarUrl);
      expect(stack.avatars.files, isEmpty);
    });

    test('kiểm tra nội dung tệp và giới hạn 2 MB', () async {
      Future<ApiResult> upload(List<int> bytes) => stack.request(
            'PUT',
            '/api/users/me/avatar',
            userId: 'an',
            body: {'avatar': base64Encode(bytes)},
          );

      expect((await upload(utf8.encode('<svg/>'))).status, 400);
      final big = [137, 80, 78, 71, 13, 10, 26, 10]
        ..addAll(List.filled(2 * 1024 * 1024, 0));
      expect((await upload(big)).status, 413);
    });
  });
}
