import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/room.dart';
import '../services/app_services.dart';
import '../services/realtime_hub.dart';
import '../theme/app_theme.dart';

/// Sảnh phòng chơi: danh sách phòng, tạo phòng và nhập mã phòng. Vào phòng
/// xong AppShell tự mở RoomScreen.
class FriendRoomScreen extends StatefulWidget {
  final String username;

  /// Mã phòng điền sẵn khi mở từ địa chỉ /phong/123456.
  final String initialCode;

  const FriendRoomScreen({
    super.key,
    required this.username,
    this.initialCode = '',
  });

  @override
  State<FriendRoomScreen> createState() => _FriendRoomScreenState();
}

class _FriendRoomScreenState extends State<FriendRoomScreen> {
  final formKey = GlobalKey<FormState>();
  late final code = TextEditingController(text: widget.initialCode);
  late final name = TextEditingController(text: 'Phòng của ${widget.username}');
  final password = TextEditingController();

  bool isPrivate = false;
  String hostColor = 'red';
  int minutes = 10;
  bool allowTextChat = true;
  bool allowVideoChat = true;

  bool loading = false;
  String? codeError;

  /// null là chưa tải được lần nào.
  List<RoomSummary>? rooms;
  late final Timer refreshTimer;

  @override
  void initState() {
    super.initState();
    loadRooms();
    refreshTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => loadRooms(),
    );
  }

  @override
  void dispose() {
    refreshTimer.cancel();
    code.dispose();
    name.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> loadRooms() async {
    try {
      final list = await AppServices.instance.room.listRooms();
      if (mounted) setState(() => rooms = list);
    } on HubException {
      // Mất mạng: giữ danh sách cũ, lần sau tải lại.
    }
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Trả về câu lỗi, null nếu thành công.
  Future<String?> run(Future<void> Function() action) async {
    if (loading) return null;
    setState(() => loading = true);
    try {
      await action();
      return null;
    } on HubException catch (e) {
      return e.message;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> createRoom() async {
    if (!formKey.currentState!.validate()) return;
    final error = await run(
      () => AppServices.instance.room.createRoom(
        RoomOptions(
          name: name.text.trim(),
          isPrivate: isPrivate,
          password: isPrivate ? password.text : '',
          hostColor: hostColor,
          minutes: minutes,
          allowTextChat: allowTextChat,
          allowVideoChat: allowVideoChat,
        ),
      ),
    );
    if (error != null && mounted) showMessage(error);
  }

  Future<void> joinByCode() async {
    final value = code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(value)) {
      setState(() => codeError = 'Mã phòng phải gồm 6 chữ số');
      return;
    }
    final room = rooms?.where((r) => r.code == value).firstOrNull;
    if (room?.isPrivate ?? false) return askPassword(value);
    final error = await run(() => AppServices.instance.room.joinRoom(value));
    if (error == null || !mounted) return;
    if (error.contains('cần mật khẩu')) return askPassword(value);
    setState(() => codeError = error);
  }

  Future<void> joinFromList(RoomSummary room) async {
    if (room.isPrivate) return askPassword(room.code);
    final error = await run(
      () => AppServices.instance.room.joinRoom(room.code),
    );
    if (error == null || !mounted) return;
    showMessage(error);
    unawaited(loadRooms());
  }

  Future<void> askPassword(String roomCode) => showDialog<void>(
    context: context,
    builder: (_) => _PasswordDialog(roomCode: roomCode),
  );

  Widget card(String title, IconData icon, List<Widget> children) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppTheme.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, color: AppTheme.gold, size: 22),
            const SizedBox(width: 10),
            Text(
              title,
              style: const TextStyle(
                color: AppTheme.gold,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...children,
      ],
    ),
  );

  Widget chips<T>(
    String label,
    List<(T, String)> options,
    T value,
    ValueChanged<T> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            for (final (option, text) in options)
              ChoiceChip(
                label: Text(text),
                selected: option == value,
                onSelected: (_) => setState(() => onChanged(option)),
              ),
          ],
        ),
      ],
    ),
  );

  Widget createCard() => card('Tạo phòng', Icons.add_home_outlined, [
    Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: name,
            maxLength: 50,
            decoration: const InputDecoration(labelText: 'Tên phòng'),
            validator: (value) => (value?.trim().length ?? 0) < 5
                ? 'Tên phòng gồm 5–50 ký tự'
                : null,
          ),
          const SizedBox(height: 6),
          chips(
            'Loại phòng',
            const [(false, 'Công khai'), (true, 'Riêng tư')],
            isPrivate,
            (v) => isPrivate = v,
          ),
          if (isPrivate) ...[
            TextFormField(
              controller: password,
              maxLength: 16,
              decoration: const InputDecoration(labelText: 'Mật khẩu phòng'),
              validator: (value) => (value ?? '').length < 4
                  ? 'Mật khẩu phòng gồm 4–16 ký tự'
                  : null,
            ),
            const SizedBox(height: 6),
          ],
        ],
      ),
    ),
    chips(
      'Quân của bạn',
      const [('red', 'Đỏ'), ('black', 'Đen'), ('random', 'Ngẫu nhiên')],
      hostColor,
      (v) => hostColor = v,
    ),
    chips(
      'Thời gian mỗi bên',
      const [
        (5, '5 phút'),
        (10, '10 phút'),
        (15, '15 phút'),
        (30, '30 phút'),
        (0, 'Không giới hạn'),
      ],
      minutes,
      (v) => minutes = v,
    ),
    Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        FilterChip(
          label: const Text('Cho phép chat'),
          selected: allowTextChat,
          onSelected: (v) => setState(() => allowTextChat = v),
        ),
        FilterChip(
          label: const Text('Cho phép gọi thoại, video'),
          selected: allowVideoChat,
          onSelected: (v) => setState(() => allowVideoChat = v),
        ),
      ],
    ),
    const SizedBox(height: 18),
    ElevatedButton.icon(
      onPressed: loading ? null : createRoom,
      icon: const Icon(Icons.add),
      label: const Text('TẠO PHÒNG'),
    ),
  ]);

  Widget codeCard() => card('Nhập mã phòng', Icons.tag, [
    TextField(
      controller: code,
      maxLength: 6,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onSubmitted: (_) => joinByCode(),
      onChanged: (_) {
        if (codeError != null) setState(() => codeError = null);
      },
      decoration: InputDecoration(
        hintText: 'Mã gồm 6 chữ số',
        errorText: codeError,
      ),
    ),
    const SizedBox(height: 6),
    ElevatedButton(
      onPressed: loading ? null : joinByCode,
      child: const Text('THAM GIA PHÒNG'),
    ),
  ]);

  Widget roomTile(RoomSummary room) {
    final full = room.members >= 2;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        room.isPrivate ? Icons.lock_outline : Icons.public,
        color: AppTheme.gold,
        semanticLabel: room.isPrivate ? 'Riêng tư' : 'Công khai',
      ),
      title: Text(room.name, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${room.host} · ${minutesText(room.minutes)} · ${room.members}/2',
        style: const TextStyle(color: AppTheme.muted, fontSize: 12),
      ),
      trailing: full
          ? Text(
              room.playing ? 'Đang đấu' : 'Đã đủ',
              style: const TextStyle(color: AppTheme.muted),
            )
          : OutlinedButton(
              onPressed: loading ? null : () => joinFromList(room),
              child: const Text('Vào'),
            ),
    );
  }

  Widget listCard() {
    final list = rooms;
    return card('Danh sách phòng', Icons.list_alt, [
      if (list == null || list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Text(
            list == null ? 'Đang tải danh sách phòng…' : 'Chưa có phòng nào',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted),
          ),
        )
      else
        ...list.map(roomTile),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('PHÒNG CHƠI')),
      body: GameBackground(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 850;
            final join = [codeCard(), const SizedBox(height: 16), listCard()];
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 960 : 480),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: Column(children: join)),
                            const SizedBox(width: 20),
                            Expanded(child: createCard()),
                          ],
                        )
                      : Column(
                          children: [
                            ...join,
                            const SizedBox(height: 16),
                            createCard(),
                          ],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Hỏi mật khẩu phòng riêng tư; sai thì báo và cho nhập lại.
class _PasswordDialog extends StatefulWidget {
  final String roomCode;

  const _PasswordDialog({required this.roomCode});

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final password = TextEditingController();
  bool loading = false;
  String? error;

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> join() async {
    if (loading) return;
    if (password.text.isEmpty) {
      setState(() => error = 'Vui lòng nhập mật khẩu phòng');
      return;
    }
    setState(() => loading = true);
    try {
      // Vào được thì AppShell đóng hộp thoại này và mở phòng chờ.
      await AppServices.instance.room.joinRoom(widget.roomCode, password.text);
    } on HubException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Phòng riêng tư'),
      content: TextField(
        controller: password,
        autofocus: true,
        obscureText: true,
        onSubmitted: (_) => join(),
        onChanged: (_) {
          if (error != null) setState(() => error = null);
        },
        decoration: InputDecoration(
          labelText: 'Mật khẩu phòng ${widget.roomCode}',
          errorText: error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        ElevatedButton(
          onPressed: loading ? null : join,
          child: const Text('Vào phòng'),
        ),
      ],
    );
  }
}
