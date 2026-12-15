import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'chess_screen.dart';

class FriendRoomScreen extends StatefulWidget {
  final String username;

  const FriendRoomScreen({super.key, required this.username});

  @override
  State<FriendRoomScreen> createState() => _FriendRoomScreenState();
}

class _FriendRoomScreenState extends State<FriendRoomScreen> {
  final roomController = TextEditingController();
  String? roomCode;

  void createRoom() {
    setState(() {
      roomCode = (100000 + Random().nextInt(900000)).toString();
    });
  }

  void joinRoom() {
    final code = roomController.text.trim();

    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mã phòng phải gồm 6 chữ số')),
      );
      return;
    }

    setState(() => roomCode = code);
  }

  void startGame() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChessScreen(
          username: widget.username,
          opponent: 'Bạn bè (Demo)',
          mode: 'Phòng $roomCode',
          minutes: 10,
        ),
      ),
    );
  }

  @override
  void dispose() {
    roomController.dispose();
    super.dispose();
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
                  Text(
                    roomCode == null ? 'Chơi cùng bạn bè' : 'Phòng chờ',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.gold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (roomCode == null) ...[
                    ElevatedButton.icon(
                      onPressed: createRoom,
                      icon: const Icon(Icons.add),
                      label: const Text('TẠO PHÒNG'),
                    ),
                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 20),
                    TextField(
                      controller: roomController,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        labelText: 'Nhập mã phòng',
                        prefixIcon: Icon(Icons.tag),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: joinRoom,
                      child: const Text('THAM GIA PHÒNG'),
                    ),
                  ] else ...[
                    const Text(
                      'Mã phòng mô phỏng',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          roomCode!,
                          style: const TextStyle(
                            fontSize: 36,
                            letterSpacing: 5,
                            color: AppTheme.gold,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: roomCode!));
                          },
                          icon: const Icon(Icons.copy),
                          tooltip: 'Sao chép mã phòng',
                        ),
                      ],
                    ),
                    const Divider(),
                    ListTile(
                      leading: CircleAvatar(
                        child: Text(
                          widget.username.isEmpty
                              ? '?'
                              : widget.username[0].toUpperCase(),
                        ),
                      ),
                      title: Text(widget.username),
                      subtitle: const Text('Người chơi 1'),
                    ),
                    const ListTile(
                      leading: CircleAvatar(child: Icon(Icons.person_add)),
                      title: Text('Bạn bè (Demo)'),
                      subtitle: Text('Người chơi 2'),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: startGame,
                      child: const Text('BẮT ĐẦU DEMO'),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() => roomCode = null);
                      },
                      child: const Text('Rời phòng'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
