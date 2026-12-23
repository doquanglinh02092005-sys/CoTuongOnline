import 'package:material_ui/material_ui.dart';

import '../app_shell.dart';
import '../services/app_services.dart';
import '../theme/app_theme.dart';
import '../widgets/gold_button.dart';
import '../widgets/user_avatar.dart';

import 'bot_setup_screen.dart';
import 'chess_screen.dart';
import 'setup_screen.dart';
import 'matchmaking_screen.dart';
import 'friend_room_screen.dart';

class HomeScreen extends StatefulWidget {
  final String username;

  const HomeScreen({super.key, required this.username});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool sound = true;

  String? get avatar => AppServices.instance.auth.user?.avatar;

  // Chuyển màn hình, chỉ mở được khi còn đăng nhập
  void openPage(Widget page) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AuthGuard(builder: (_) => page)),
    );
  }

  // Hai người chơi
  void playLocal() {
    openPage(
      ChessScreen(
        username: widget.username,
        opponent: 'Người chơi 2',
        mode: 'Hai người chơi',
        minutes: 10,
      ),
    );
  }

  // Chơi với máy
  void playBot() {
    openPage(BotSetupScreen(username: widget.username));
  }

  // Chơi Online
  void playOnline() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surface,

        title: const Text(
          'CHƠI ONLINE',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.gold, fontWeight: FontWeight.bold),
        ),

        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.public, size: 55, color: AppTheme.gold),

                const SizedBox(height: 16),

                const Text(
                  'Chọn cách tìm đối thủ',
                  style: TextStyle(color: AppTheme.muted),
                ),

                const SizedBox(height: 24),

                GoldButton(
                  title: 'Đấu ngẫu nhiên',
                  subtitle: 'Tìm người chơi trực tuyến',
                  symbol: '將',
                  onTap: () {
                    Navigator.pop(dialogContext);

                    openPage(MatchmakingScreen(username: widget.username));
                  },
                ),

                const SizedBox(height: 18),

                GoldButton(
                  title: 'Chơi với bạn',
                  subtitle: 'Tạo hoặc nhập mã phòng',
                  symbol: '帥',
                  onTap: () {
                    Navigator.pop(dialogContext);

                    openPage(FriendRoomScreen(username: widget.username));
                  },
                ),

                const SizedBox(height: 12),
              ],
            ),
          ),
        ),

        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
            },
            child: const Text('Quay lại'),
          ),
        ],
      ),
    );
  }

  // Chế độ xếp quân
  void openSetup() {
    openPage(SetupScreen(username: widget.username));
  }

  // Tùy chỉnh bàn cờ - chờ phát triển
  void showThemes() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Chức năng tùy chỉnh bàn cờ đang được phát triển.'),
      ),
    );
  }

  // Đăng xuất
  Future<void> logout() async {
    final confirmed = await showDialog<bool>(
      context: context,

      builder: (dialogContext) => AlertDialog(
        title: const Text('Đăng xuất'),

        content: const Text('Bạn có muốn đăng xuất khỏi CoTuong?'),

        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, false);
            },
            child: const Text('Hủy'),
          ),

          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    await AppServices.instance.auth.logout();
  }

  // Hồ sơ cá nhân
  void showProfile() {
    showDialog(
      context: context,

      builder: (dialogContext) => AlertDialog(
        title: const Text('Hồ sơ cá nhân'),

        content: SizedBox(
          width: 360,

          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                UserAvatar(name: widget.username, image: avatar, radius: 45),

                const SizedBox(height: 16),

                Text(
                  widget.username,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 6),

                const Text(
                  'Kỳ thủ CoTuong',
                  style: TextStyle(color: AppTheme.muted),
                ),

                const SizedBox(height: 20),
                const Divider(),
                const SizedBox(height: 10),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,

                  children: [
                    statistic('Trận đấu', '0'),
                    statistic('Thắng', '0'),
                    statistic('Thua', '0'),
                  ],
                ),

                const SizedBox(height: 15),

                const Text(
                  'Dữ liệu thống kê minh họa',
                  style: TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ],
            ),
          ),
        ),

        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
            },
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Widget statistic(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.bold,
            color: AppTheme.gold,
          ),
        ),

        const SizedBox(height: 4),

        Text(
          label,
          style: const TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
      ],
    );
  }

  // Lịch sử thi đấu
  void showHistory() {
    showDialog(
      context: context,

      builder: (dialogContext) => AlertDialog(
        title: const Text('Lịch sử thi đấu'),

        content: const SizedBox(
          width: 350,
          height: 170,

          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,

            children: [
              Icon(Icons.history, size: 58, color: AppTheme.gold),

              SizedBox(height: 18),

              Text(
                'Chưa có lịch sử thi đấu',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),

              SizedBox(height: 8),

              Text(
                'Chức năng đang chờ kết nối Backend.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
            ],
          ),
        ),

        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
            },
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  // Cài đặt
  void showSettings() {
    showDialog(
      context: context,

      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          return AlertDialog(
            title: const Text('Cài đặt'),

            content: SizedBox(
              width: 380,

              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,

                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.volume_up_outlined),

                      title: const Text('Âm thanh'),

                      subtitle: const Text('Tùy chọn mô phỏng'),

                      value: sound,

                      onChanged: (value) {
                        update(() {
                          sound = value;
                        });
                      },
                    ),

                    const Divider(),

                    ListTile(
                      leading: const Icon(
                        Icons.palette_outlined,
                        color: AppTheme.gold,
                      ),

                      title: const Text('Giao diện bàn cờ'),

                      subtitle: const Text('Thay đổi màu bàn cờ'),

                      trailing: const Icon(Icons.chevron_right),

                      onTap: () {
                        Navigator.pop(dialogContext);
                        showThemes();
                      },
                    ),

                    const Divider(),

                    const ListTile(
                      leading: Icon(Icons.info_outline),

                      title: Text('Phiên bản'),

                      subtitle: Text('CoTuong 1.0 - Front-end'),
                    ),
                  ],
                ),
              ),
            ),

            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                },
                child: const Text('Hoàn tất'),
              ),
            ],
          );
        },
      ),
    );
  }

  // Thanh thông tin tài khoản
  Widget header() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),

      child: Row(
        children: [
          UserAvatar(name: widget.username, image: avatar),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  widget.username,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.gold,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 4),

                const Text(
                  'Kỳ thủ CoTuong',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
            ),
          ),

          IconButton(
            tooltip: 'Hồ sơ cá nhân',
            onPressed: showProfile,

            icon: const Icon(Icons.person_outline, color: AppTheme.gold),
          ),

          IconButton(
            tooltip: 'Cài đặt',
            onPressed: showSettings,

            icon: const Icon(Icons.settings_outlined, color: AppTheme.gold),
          ),

          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: logout,

            icon: const Icon(Icons.logout, color: AppTheme.gold),
          ),
        ],
      ),
    );
  }

  // Logo và lời giới thiệu
  Widget introduction() {
    return const Column(
      mainAxisSize: MainAxisSize.min,

      children: [
        GameCrest(),

        SizedBox(height: 26),

        Text(
          'Một bàn cờ.\nVạn chiến thuật.',
          textAlign: TextAlign.center,

          style: TextStyle(
            fontFamily: 'Georgia',
            fontSize: 25,
            fontWeight: FontWeight.bold,
            color: AppTheme.gold,
            height: 1.5,
          ),
        ),

        SizedBox(height: 14),

        Text(
          'Khám phá kỳ đạo phương Đông.\n'
          'So tài trí tuệ cùng những người bạn.',
          textAlign: TextAlign.center,

          style: TextStyle(color: AppTheme.muted, fontSize: 14, height: 1.7),
        ),
      ],
    );
  }

  // Các nút chức năng phụ
  Widget quickAction({
    required String label,
    required IconData icon,
    required VoidCallback action,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,

      children: [
        Container(
          width: 46,
          height: 46,

          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(12),

            border: Border.all(color: const Color(0xFF806039)),
          ),

          child: IconButton(
            onPressed: action,
            tooltip: label,

            icon: Icon(icon, size: 22, color: AppTheme.gold),
          ),
        ),

        const SizedBox(height: 8),

        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppTheme.muted),
        ),
      ],
    );
  }

  // Các chế độ chơi chính
  Widget gameMenu() {
    return Column(
      mainAxisSize: MainAxisSize.min,

      crossAxisAlignment: CrossAxisAlignment.stretch,

      children: [
        const Text(
          'CHỌN CHẾ ĐỘ CHƠI',

          style: TextStyle(
            color: AppTheme.gold,
            fontSize: 12,
            letterSpacing: 2.5,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 12),

        Text(
          'Chào mừng, ${widget.username}!',

          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
        ),

        const SizedBox(height: 20),

        GoldButton(
          title: 'Hai người chơi',
          subtitle: 'Thi đấu trên cùng một máy tính',
          symbol: '帥',
          onTap: playLocal,
        ),

        const SizedBox(height: 18),

        GoldButton(
          title: 'Chơi với máy',
          subtitle: 'Chọn mức độ và luyện tập cùng Bot',
          symbol: '炮',
          onTap: playBot,
        ),

        const SizedBox(height: 18),

        GoldButton(
          title: 'Chơi Online',
          subtitle: 'Tìm đối thủ hoặc chơi với bạn',
          symbol: '將',
          onTap: playOnline,
        ),

        const SizedBox(height: 18),

        GoldButton(
          title: 'Xếp quân',
          subtitle: 'Tự thiết lập thế cờ yêu thích',
          symbol: '車',
          onTap: openSetup,
        ),

        const SizedBox(height: 28),

        Wrap(
          alignment: WrapAlignment.spaceEvenly,
          spacing: 22,
          runSpacing: 15,

          children: [
            quickAction(
              label: 'Hồ sơ',
              icon: Icons.person_outline,
              action: showProfile,
            ),

            quickAction(
              label: 'Lịch sử',
              icon: Icons.history,
              action: showHistory,
            ),

            quickAction(
              label: 'Bàn cờ',
              icon: Icons.palette_outlined,
              action: showThemes,
            ),

            quickAction(
              label: 'Cài đặt',
              icon: Icons.settings_outlined,
              action: showSettings,
            ),
          ],
        ),
      ],
    );
  }

  // Bố cục toàn bộ trang chủ
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GameBackground(
        child: SafeArea(
          child: Column(
            children: [
              header(),

              Divider(
                indent: 28,
                endIndent: 28,

                color: AppTheme.gold.withValues(alpha: 0.2),
              ),

              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final desktop = constraints.maxWidth >= 900;

                    return Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),

                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1080),

                          child: desktop
                              ? Row(
                                  children: [
                                    Expanded(child: introduction()),

                                    const SizedBox(width: 55),

                                    SizedBox(width: 440, child: gameMenu()),
                                  ],
                                )
                              : Column(
                                  children: [
                                    introduction(),

                                    const SizedBox(height: 32),

                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 440,
                                      ),

                                      child: gameMenu(),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              const Padding(
                padding: EdgeInsets.all(14),

                child: Text(
                  'CoTuong © 2026 • Tinh hoa kỳ đạo Việt',
                  textAlign: TextAlign.center,

                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
