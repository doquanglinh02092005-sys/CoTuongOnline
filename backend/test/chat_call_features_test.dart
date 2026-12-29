import 'package:co_tuong_backend/services/chat_filter.dart';
import 'package:test/test.dart';

import 'feature_stack.dart';
import 'test_fakes.dart';

void main() {
  late FeatureStack stack;
  late FakeWebSocketChannel an;
  late FakeWebSocketChannel binh;
  late String roomId;

  Future<void> start(FeatureStack created) async {
    stack = created;
    stack.addUser('an');
    stack.addUser('binh');
    stack.addUser('chi');
    roomId = await stack.seatTwo('an', 'binh');
    an = stack.connect('an');
    binh = stack.connect('binh');
  }

  setUp(() => start(FeatureStack(bannedWords: ['ngu', 'đồ tồi'])));
  tearDown(() => stack.dispose());

  Future<void> say(FakeWebSocketChannel channel, String content) async {
    channel.sendFromClient('chat:send', {'roomId': roomId, 'content': content});
    await settle();
  }

  Future<ApiResult> history(String userId, [String query = '']) =>
      stack.request(
        'GET',
        '/api/rooms/$roomId/messages$query',
        userId: userId,
      );

  group('MC 103, MC 128 - chat và lịch sử', () {
    test('hai máy nhận cùng thứ tự, tin được lưu', () async {
      await say(an, 'một');
      await say(binh, 'hai');

      for (final channel in [an, binh]) {
        expect((await eventData(channel, 'chat:message'))['content'], 'một');
        expect(
          (await eventData(channel, 'chat:message', skipCount: 1))['content'],
          'hai',
        );
      }
      expect(stack.chatMessages.store, hasLength(2));
    });

    test('người ngoài phòng bị từ chối gửi và xem', () async {
      final chi = stack.connect('chi');

      await say(chi, 'chào');

      expect((await eventData(chi, 'hub:error'))['code'], 'NOT_IN_ROOM');
      expect((await history('chi')).status, 403);
      expect(stack.chatMessages.store, isEmpty);
    });

    test('100 tin mới nhất, cuộn lên lấy thêm 50', () async {
      for (var i = 1; i <= 160; i++) {
        stack.clock.advance(const Duration(seconds: 2));
        await stack.chat.send(userId: 'an', roomId: roomId, content: 'tin $i');
      }

      final latest = (await history('binh')).body;
      final newest = latest['messages'] as List<dynamic>;
      expect(newest, hasLength(100));
      expect((newest.first as Map)['content'], 'tin 61');
      expect(latest['hasMore'], isTrue);

      final seq = (newest.first as Map)['seq'];
      final older =
          (await history('binh', '?before=$seq')).body['messages'] as List;
      expect(older, hasLength(50));
      expect((older.first as Map)['content'], 'tin 11');
    });
  });

  group('MC 129, MC 130 - kiểm tra nội dung', () {
    test('bỏ HTML và ký tự điều khiển, giữ chữ thường', () {
      expect(ChatSanitizer.clean('<b>chào</b>\u0007 bạn'), 'chào bạn');
      expect(ChatSanitizer.clean('2 < 3'), '2 < 3');
      expect(ChatSanitizer.clean('<<b>i>x'), 'x');
    });

    test('tin trống hoặc quá 500 ký tự bị từ chối kèm câu tiếng Việt',
        () async {
      await say(an, '   ');
      expect((await eventData(an, 'hub:error'))['code'], 'MESSAGE_EMPTY');

      await say(an, 'a' * 501);
      final tooLong = await eventData(an, 'hub:error', skipCount: 1);
      expect(tooLong['code'], 'MESSAGE_TOO_LONG');
      expect(tooLong['message'], contains('500'));

      await say(an, 'a' * 500);
      expect(stack.chatMessages.store, hasLength(1));
    });

    test('tối đa 5 tin trong 5 giây', () async {
      for (var i = 0; i < 5; i++) {
        await say(an, '😀 $i');
      }
      await say(an, 'tin thứ sáu');

      final error = await eventData(an, 'hub:error');
      expect(error['message'], 'Bạn gửi nhanh quá, đợi chút nhé');
      expect(stack.chatMessages.store, hasLength(5));

      stack.clock.advance(const Duration(seconds: 5));
      await say(an, 'tin sau');
      expect(stack.chatMessages.store, hasLength(6));
    });

    test('che từ cấm, không che nhầm từ dài hơn', () async {
      await say(an, 'Ngu quá, đồ tồi! người ngủ nguyên ngày');

      expect(
        stack.chatMessages.store.single.content,
        '*** quá, ***! người ngủ nguyên ngày',
      );
    });
  });

  group('MC 131 - thu hồi tin nhắn', () {
    test('chỉ người gửi, trong 5 phút; tải lại vẫn thấy đã thu hồi', () async {
      await say(an, 'bí mật');
      final id = stack.chatMessages.store.single.id;

      binh.sendFromClient('chat:recall', {'messageId': id});
      expect((await eventData(binh, 'hub:error'))['code'], 'RECALL_NOT_OWNER');

      an.sendFromClient('chat:recall', {'messageId': id});
      final recalled = await eventData(binh, 'chat:recalled');
      expect(recalled['notice'], 'Tin nhắn đã được thu hồi');

      final message =
          ((await history('binh')).body['messages'] as List).single as Map;
      expect(message['recalled'], isTrue);
      expect(message['content'], isNull);
    });

    test('quá 5 phút thì bị từ chối', () async {
      await say(an, 'cũ');
      stack.clock.advance(const Duration(minutes: 5, seconds: 1));

      an.sendFromClient('chat:recall', {
        'messageId': stack.chatMessages.store.single.id,
      });

      expect((await eventData(an, 'hub:error'))['code'], 'RECALL_EXPIRED');
    });
  });

  group('MC 135 - gọi thoại và video', () {
    Future<void> call(
      FakeWebSocketChannel channel,
      String action, [
      Map<String, dynamic> data = const {},
    ]) async {
      channel.sendFromClient('call:$action', {'roomId': roomId, ...data});
      await settle();
    }

    test('mời, chấp nhận, chuyển tín hiệu và kết thúc', () async {
      await call(an, 'invite', {'video': false});
      expect((await eventData(binh, 'call:incoming'))['video'], isFalse);

      await call(binh, 'accept');
      await eventData(an, 'call:accepted');
      await call(an, 'signal', {
        'signal': {'sdp': 'x'},
      });
      expect((await eventData(binh, 'call:signal'))['signal'], {'sdp': 'x'});

      await call(binh, 'end');
      expect((await eventData(an, 'call:ended'))['byUserId'], 'binh');
    });

    test('từ chối và hủy đều báo cho bên kia', () async {
      await call(an, 'invite');
      await call(binh, 'reject');
      await eventData(an, 'call:rejected');

      await call(an, 'invite');
      await call(an, 'cancel');
      await eventData(binh, 'call:cancelled');
    });

    test('không trả lời sau thời gian chờ', () async {
      await stack.dispose();
      await start(FeatureStack(ringTimeout: const Duration(milliseconds: 100)));

      await call(an, 'invite');

      expect(
        (await eventData(an, 'call:no_answer'))['message'],
        'Không trả lời',
      );
      expect(stack.calls.callIn(roomId), isNull);
    });

    test('phòng chỉ có một người thì không gọi được', () async {
      await stack.hub.leaveRoom(roomId: roomId, userId: 'binh');

      await call(an, 'invite');

      expect(
        (await eventData(an, 'hub:error'))['code'],
        'CALL_NEEDS_TWO_PLAYERS',
      );
    });
  });
}
