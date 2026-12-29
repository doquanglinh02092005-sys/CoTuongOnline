import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../demo/demo_server.dart';
import '../services/app_config.dart';
import '../services/app_services.dart';
import '../services/auth_api.dart';
import '../services/pending_activation.dart';
import '../theme/app_theme.dart';

/// Che bớt email khi hiển thị: linhdo@gmail.com thành li***@gmail.com.
String maskEmail(String email) {
  final at = email.indexOf('@');
  if (at <= 0) return email;
  return '${email.substring(0, at > 2 ? 2 : 1)}***${email.substring(at)}';
}

/// Nhập mã OTP 6 số sau khi đăng ký, gửi lại được sau 60 giây.
class OtpScreen extends StatefulWidget {
  final String email;

  /// Lỗi cần báo ngay khi mở, ví dụ chưa gửi được thư lúc đăng ký.
  final String? initialError;

  /// Không bắt chờ 60 giây; nếu gửi lại quá sớm thì máy chủ báo còn bao lâu.
  final bool canResendNow;

  const OtpScreen({
    super.key,
    required this.email,
    this.initialError,
    this.canResendNow = false,
  });

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  static const length = 6;
  static const resendSeconds = 60;

  final code = TextEditingController();
  final focus = FocusNode();

  AuthApi get api => AppServices.instance.auth.api;

  Timer? timer;
  int secondsLeft = resendSeconds;
  bool loading = false;
  String? errorText;

  @override
  void initState() {
    super.initState();
    PendingActivation.save(AppServices.instance.prefs, widget.email);
    errorText = widget.initialError;
    if (widget.canResendNow) {
      secondsLeft = 0;
    } else {
      startCountdown();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    code.dispose();
    focus.dispose();
    super.dispose();
  }

  void startCountdown([int seconds = resendSeconds]) {
    final end = DateTime.now().add(Duration(seconds: seconds));
    secondsLeft = seconds;
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      // Tính theo giờ thật vì trình duyệt làm chậm Timer ở tab ẩn.
      final left = (end.difference(DateTime.now()).inMilliseconds / 1000)
          .ceil();
      setState(() => secondsLeft = left < 0 ? 0 : left);
      if (left <= 0) t.cancel();
    });
  }

  Future<void> verify() async {
    if (loading) return;
    if (code.text.length < length) {
      setState(() => errorText = 'Vui lòng nhập đủ 6 số');
      return;
    }
    setState(() {
      loading = true;
      errorText = null;
    });
    try {
      await api.verifyOtp(widget.email, code.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Xác thực thành công! Bạn có thể đăng nhập.'),
        ),
      );
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted || leaveIfSettled(e)) return;
      code.clear();
      setState(() {
        loading = false;
        errorText = e.message;
      });
      focus.requestFocus();
    }
  }

  /// Tài khoản không còn chờ xác thực thì rời màn này, ở lại cũng vô ích.
  bool leaveIfSettled(ApiException error) {
    if (error.code != 'ALREADY_ACTIVATED' &&
        error.code != 'ACCOUNT_NOT_FOUND') {
      return false;
    }
    showMessage(error.message);
    Navigator.pop(context);
    return true;
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> resend() async {
    setState(() {
      errorText = null;
      startCountdown();
    });
    code.clear();
    try {
      await api.resendOtp(widget.email);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã gửi lại mã OTP')));
    } on ApiException catch (e) {
      if (!mounted || leaveIfSettled(e)) return;
      final wait = e.details['retryAfterSeconds'];
      if (wait is int) {
        showMessage(e.message);
        setState(() => startCountdown(wait));
        return;
      }
      timer?.cancel();
      setState(() {
        secondsLeft = 0;
        errorText = e.message;
      });
    }
  }

  Widget digitBox(int index) {
    final text = code.text;
    final active = focus.hasFocus && index == text.length.clamp(0, length - 1);
    return Expanded(
      child: Container(
        height: 56,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF241C17),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            width: active ? 2 : 1,
            color: errorText != null
                ? AppTheme.danger
                : active
                ? AppTheme.gold
                : const Color(0xFF67513D),
          ),
        ),
        child: Text(
          index < text.length ? text[index] : '',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppTheme.gold,
          ),
        ),
      ),
    );
  }

  // Một ô nhập trong suốt phủ lên sáu ô hiển thị, nhờ vậy dán mã vẫn được.
  Widget codeInput() {
    return SizedBox(
      height: 56,
      child: Stack(
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([code, focus]),
            builder: (context, _) =>
                Row(children: [for (var i = 0; i < length; i++) digitBox(i)]),
          ),
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: code,
                focusNode: focus,
                autofocus: true,
                enabled: !loading,
                showCursor: false,
                enableInteractiveSelection: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(length),
                ],
                onChanged: (value) {
                  if (errorText != null) setState(() => errorText = null);
                  if (value.length == length) verify();
                },
                onSubmitted: (_) => verify(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Rời màn này (bấm quay lại hoặc xác thực xong) thì không mở lại sau F5.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) PendingActivation.clear(AppServices.instance.prefs);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('XÁC THỰC TÀI KHOẢN')),
        body: GameBackground(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Container(
                width: 440,
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.mark_email_read_outlined,
                      size: 56,
                      color: AppTheme.gold,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Nhập mã OTP',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Mã gồm 6 số đã được gửi tới\n${maskEmail(widget.email)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppTheme.muted, height: 1.5),
                    ),
                    if (AppConfig.isDemo)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Chế độ demo: mã là ${DemoServer.demoOtp}',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                      ),
                    const SizedBox(height: 24),
                    codeInput(),
                    if (errorText != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.danger,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: loading ? null : verify,
                      child: Text(loading ? 'ĐANG XÁC THỰC...' : 'XÁC NHẬN'),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: secondsLeft > 0 || loading ? null : resend,
                      child: Text(
                        secondsLeft > 0
                            ? 'Gửi lại mã sau ${secondsLeft}s'
                            : 'Gửi lại mã',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
