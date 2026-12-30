import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'game/game_controller.dart';
import 'models/room.dart';
import 'screens/bot_setup_screen.dart';
import 'screens/chess_screen.dart';
import 'screens/friend_room_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/otp_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/restore_game_screen.dart';
import 'screens/room_screen.dart';
import 'services/active_game.dart';
import 'services/app_services.dart';
import 'services/pending_activation.dart';
import 'services/realtime_hub.dart';
import 'theme/app_theme.dart';
import 'widgets/call_overlay.dart';
import 'widgets/invite_dialog.dart';

/// Địa chỉ các trang mở thẳng được trên trình duyệt. Trang cần đăng nhập nằm
/// trong [AuthGuard]: chưa đăng nhập thì hiện trang đăng nhập, đăng nhập xong
/// thì hiện đúng trang đang định mở.
abstract final class AppRoutes {
  static const rooms = '/sanh';
  static const bot = '/choi-voi-may';
  static const profile = '/ho-so';

  /// Ván đang chơi được mở lại từ dữ liệu đã lưu, không mở bằng địa chỉ.
  static const game = '/van-dau';

  /// /phong/123456 mở sảnh và điền sẵn mã phòng.
  static const room = '/phong/';

  /// null nếu không có trang này; '/' và trang đăng nhập là trang chủ, vì
  /// trang chủ tự hiện đăng nhập khi cần và tự vào sảnh khi đã đăng nhập.
  static Route<void>? open(String? name) {
    String me() => AppServices.instance.room.me;
    final WidgetBuilder? page = switch (name) {
      rooms => (_) => FriendRoomScreen(username: me()),
      bot => (_) => BotSetupScreen(username: me()),
      profile => (_) => const ProfileScreen(),
      final path? when path.startsWith(room) => (_) => FriendRoomScreen(
        username: me(),
        initialCode: path.substring(room.length),
      ),
      _ => null,
    };
    if (page == null) return null;
    return MaterialPageRoute(
      settings: RouteSettings(name: name),
      builder: (_) => AuthGuard(builder: page),
    );
  }
}

/// Chỉ cho xem [builder] khi đã đăng nhập, nếu không thì hiện trang đăng nhập.
class AuthGuard extends StatelessWidget {
  final WidgetBuilder builder;

  const AuthGuard({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    final auth = AppServices.instance.auth;
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) =>
          auth.isLoggedIn ? builder(context) : const LoginScreen(),
    );
  }
}

/// Khung app: giữ Navigator và điều hướng theo trạng thái phòng, ván đấu.
///
/// Mọi đường vào phòng (tạo, nhập mã, nhận lời mời, F5) đều đi qua đây nên
/// các màn hình chỉ cần gọi RoomController.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final navigatorKey = GlobalKey<NavigatorState>();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  final subscriptions = <StreamSubscription<dynamic>>[];

  AppServices get services => AppServices.instance;

  bool roomOpen = false;
  String? openGameId;

  /// Đang hiện màn "Đang tải ván đấu" sau khi tải lại trang.
  bool restoring = false;

  /// Lời mời chờ hiện lần lượt, mỗi lúc một popup.
  final inviteQueue = <PendingInvite>[];
  bool showingInvite = false;

  @override
  void initState() {
    super.initState();
    // Đang chơi dở ván online thì mở màn chờ ngay từ đầu, giữ tới khi tải
    // xong từ máy chủ.
    restoring =
        services.auth.isLoggedIn &&
        ActiveGame.read(services.prefs) != null &&
        !services.room.synced;
    subscriptions.addAll([
      services.room.notices.listen(showNotice),
      services.room.invites.listen(onInvite),
    ]);
    services.room.addListener(syncRoutes);
    services.auth.addListener(onAuth);
    WidgetsBinding.instance.addPostFrameCallback((_) => resume());
  }

  @override
  void dispose() {
    for (final s in subscriptions) {
      s.cancel();
    }
    services.room.removeListener(syncRoutes);
    services.auth.removeListener(onAuth);
    super.dispose();
  }

  /// Sau khi mở app hoặc F5: nối lại Hub và mở lại ván đang dở.
  void resume() {
    if (!services.auth.isLoggedIn) {
      resumeActivation();
      return;
    }
    final local = LocalGameController.restore(services.prefs);
    if (local != null && !restoring) {
      push(
        AppRoutes.game,
        ChessScreen(
          username: services.room.me,
          opponent: local.opponent,
          mode: local.mode,
          controller: local,
        ),
      );
    }
    unawaited(services.room.start());
  }

  void stopRestoring() {
    ActiveGame.clear(services.prefs);
    restoring = false;
    backToFirst();
  }

  /// F5 khi đang nhập mã OTP thì mở lại đúng màn đó.
  void resumeActivation() {
    final email = PendingActivation.read(services.prefs);
    if (email == null) return;
    navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => OtpScreen(email: email, canResendNow: true),
      ),
    );
  }

  void onAuth() {
    if (services.auth.isLoggedIn) return;
    LocalGameController.clear(services.prefs);
    ActiveGame.clear(services.prefs);
    restoring = false;
    inviteQueue.clear();
    backToFirst();
  }

  void backToFirst() {
    roomOpen = false;
    openGameId = null;
    navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  /// [name] là địa chỉ hiện trên trình duyệt.
  Route<void> route(String name, Widget page) => MaterialPageRoute(
    settings: RouteSettings(name: name),
    builder: (_) => AuthGuard(builder: (_) => page),
  );

  void push(String name, Widget page) =>
      navigatorKey.currentState?.push(route(name, page));

  void syncRoutes() {
    final room = services.room.room;
    final game = services.room.game;

    if (restoring) {
      if (!services.room.synced) return;
      restoring = false;
      if (room == null || game == null) {
        stopRestoring();
        showNotice('Ván đấu không còn trên máy chủ.');
      }
    }
    if (room == null) {
      if (roomOpen) {
        ActiveGame.clear(services.prefs);
        backToFirst();
      }
      return;
    }
    if (!roomOpen) {
      backToFirst();
      roomOpen = true;
      push('${AppRoutes.room}${room.code}', const RoomScreen());
    }
    // Ván kết thúc trong lúc mình rời đi thì vẫn mở ra để xem kết quả.
    if (game != null &&
        game.gameId != openGameId &&
        (game.result == null ||
            game.gameId == ActiveGame.read(services.prefs))) {
      navigatorKey.currentState?.popUntil(
        (route) =>
            route.isFirst ||
            (route.settings.name ?? '').startsWith(AppRoutes.room),
      );
      openGameId = game.gameId;
      ActiveGame.save(services.prefs, game.gameId);
      push(AppRoutes.game, ChessScreen.online(room: services.room));
    }
  }

  void showNotice(String text) {
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void onInvite(RoomInvite invite) {
    inviteQueue.add(PendingInvite(invite));
    unawaited(showInvites());
  }

  /// Nhiều lời mời thì hiện lần lượt; lời mời hết hạn trong lúc chờ thì bỏ.
  Future<void> showInvites() async {
    if (showingInvite) return;
    showingInvite = true;
    while (mounted && inviteQueue.isNotEmpty) {
      final pending = inviteQueue.removeAt(0);
      final navigator = navigatorKey.currentState;
      if (navigator == null || pending.secondsLeft <= 0) continue;
      // Hộp thoại nằm trên Navigator gốc nên không phụ thuộc trang nào.
      final accepted = await showDialog<bool>(
        // ignore: use_build_context_synchronously
        context: navigator.context,
        barrierDismissible: false,
        builder: (_) =>
            InviteDialog(pending: pending, closed: services.room.closedInvites),
      );
      // null là hết giờ hoặc bị đóng do đổi màn hình.
      if (!mounted) return;
      if (accepted == null || !services.auth.isLoggedIn) continue;
      try {
        await services.room.answerInvite(pending.invite, accepted);
        // Đã vào phòng thì các lời mời còn lại không hiện nữa.
        if (accepted) inviteQueue.clear();
      } on HubException catch (e) {
        final online = services.hub.status.value == HubStatus.connected;
        if (accepted) {
          showNotice(online ? 'Lời mời không còn hiệu lực' : e.message);
        }
      }
    }
    showingInvite = false;
  }

  Widget home(BuildContext context) =>
      AuthGuard(builder: (_) => HomeScreen(username: services.room.me));

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cờ Tướng Online',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: messengerKey,
      builder: (context, child) =>
          CallOverlay(call: services.call, child: child!),
      // Địa chỉ lạ gõ trên trình duyệt thì về trang chủ.
      onGenerateRoute: (settings) =>
          AppRoutes.open(settings.name) ?? MaterialPageRoute(builder: home),
      onGenerateInitialRoutes: (name) => [
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/'),
          builder: home,
        ),
        if (restoring)
          route(
            AppRoutes.game,
            RestoreGameScreen(room: services.room, onCancel: stopRestoring),
          )
        else
          ?AppRoutes.open(name),
      ],
    );
  }
}
