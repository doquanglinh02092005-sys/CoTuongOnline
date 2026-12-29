import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'game/game_controller.dart';
import 'models/room.dart';
import 'screens/chess_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/otp_screen.dart';
import 'screens/room_screen.dart';
import 'services/app_services.dart';
import 'services/pending_activation.dart';
import 'services/realtime_hub.dart';
import 'theme/app_theme.dart';
import 'widgets/call_overlay.dart';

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

  @override
  void initState() {
    super.initState();
    subscriptions.addAll([
      services.room.notices.listen(showNotice),
      services.call.notices.listen(showNotice),
      services.room.invites.listen(showInvite),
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
    if (local != null) {
      push(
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
    backToFirst();
  }

  void backToFirst() {
    roomOpen = false;
    openGameId = null;
    navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  void push(Widget page) {
    navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: '/${page.runtimeType}'),
        builder: (_) => AuthGuard(builder: (_) => page),
      ),
    );
  }

  void syncRoutes() {
    final room = services.room.room;
    final game = services.room.game;

    if (room == null) {
      if (roomOpen) backToFirst();
      return;
    }
    if (!roomOpen) {
      backToFirst();
      roomOpen = true;
      push(const RoomScreen());
    }
    if (game != null && game.result == null && game.gameId != openGameId) {
      navigatorKey.currentState?.popUntil(
        (route) => route.isFirst || route.settings.name == '/$RoomScreen',
      );
      openGameId = game.gameId;
      push(ChessScreen.online(room: services.room));
    }
  }

  void showNotice(String text) {
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> showInvite(RoomInvite invite) async {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surface,
        icon: const Icon(Icons.mail_outline, size: 44, color: AppTheme.gold),
        title: const Text('Lời mời vào phòng'),
        content: Text(
          '${invite.from} mời bạn vào phòng ${invite.roomCode}, '
          '${invite.minutes} phút mỗi bên.',
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Từ chối'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Chấp nhận'),
          ),
        ],
      ),
    );
    if (accepted == null) return;
    try {
      await services.room.answerInvite(invite, accepted);
    } on HubException catch (e) {
      showNotice(e.message);
    }
  }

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
      home: AuthGuard(builder: (_) => HomeScreen(username: services.room.me)),
    );
  }
}
