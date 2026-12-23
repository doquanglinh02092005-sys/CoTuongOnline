import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_services.dart';
import '../services/realtime_hub.dart';
import '../theme/app_theme.dart';

/// Tạo phòng hoặc nhập mã phòng. Vào phòng xong AppShell tự mở RoomScreen.
class FriendRoomScreen extends StatefulWidget {
  final String username;

  const FriendRoomScreen({super.key, required this.username});

  @override
  State<FriendRoomScreen> createState() => _FriendRoomScreenState();
}

class _FriendRoomScreenState extends State<FriendRoomScreen> {
  final roomController = TextEditingController();
  int minutes = 10;
  bool loading = false;
  String? errorText;

  @override
  void dispose() {
    roomController.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (loading) return;
    setState(() {
      loading = true;
      errorText = null;
    });
    try {
      await action();
    } on HubException catch (e) {
      if (mounted) setState(() => errorText = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void createRoom() => run(() => AppServices.instance.room.createRoom(minutes));

  void joinRoom() {
    final code = roomController.text.trim();

    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => errorText = 'Mã phòng phải gồm 6 chữ số');
      return;
    }

    run(() => AppServices.instance.room.joinRoom(code));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CHƠI VỚI BẠN')),
      body: GameBackground(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              width: 440,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.gold),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.groups, size: 64, color: AppTheme.gold),
                  const SizedBox(height: 20),
                  const Text(
                    'Chơi cùng bạn bè',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.gold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Thời gian mỗi người',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      for (final time in const [5, 10, 15])
                        ChoiceChip(
                          label: Text('$time phút'),
                          selected: minutes == time,
                          onSelected: (_) => setState(() => minutes = time),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton.icon(
                    onPressed: loading ? null : createRoom,
                    icon: const Icon(Icons.add),
                    label: const Text('TẠO PHÒNG'),
                  ),
                  const SizedBox(height: 20),
                  const Divider(),
                  const SizedBox(height: 20),
                  TextField(
                    controller: roomController,
                    maxLength: 6,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => joinRoom(),
                    onChanged: (_) {
                      if (errorText != null) setState(() => errorText = null);
                    },
                    decoration: InputDecoration(
                      labelText: 'Nhập mã phòng',
                      prefixIcon: const Icon(Icons.tag),
                      errorText: errorText,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: loading ? null : joinRoom,
                    child: const Text('THAM GIA PHÒNG'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
