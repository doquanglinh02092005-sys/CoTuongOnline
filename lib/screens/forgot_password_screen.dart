import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../demo/demo_server.dart';
import '../services/account_rules.dart';
import '../services/app_config.dart';
import '../services/app_services.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import 'otp_screen.dart' show maskEmail;

/// Quên mật khẩu: nhập email để nhận mã OTP, rồi nhập mã và mật khẩu mới.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const resendSeconds = 60;

  final emailKey = GlobalKey<FormState>();
  final resetKey = GlobalKey<FormState>();

  final email = TextEditingController();
  final code = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();

  AuthApi get api => AppServices.instance.auth.api;

  /// Email đã được gửi mã; null khi còn ở bước nhập email.
  String? sentTo;

  bool loading = false;
  bool hidePassword = true;
  String? errorText;
  String? passwordError;

  Timer? timer;
  int secondsLeft = 0;

  @override
  void dispose() {
    timer?.cancel();
    email.dispose();
    code.dispose();
    password.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void startCountdown(int seconds) {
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

  // Gửi mã lần đầu hoặc gửi lại
  Future<void> sendCode() async {
    if (loading) return;
    if (sentTo == null && !emailKey.currentState!.validate()) return;
    final resending = sentTo != null;
    final address = sentTo ?? email.text.trim();

    FocusScope.of(context).unfocus();
    setState(() {
      loading = true;
      errorText = null;
    });
    try {
      await api.forgotPassword(address);
      if (!mounted) return;
      code.clear();
      setState(() {
        sentTo = address;
        startCountdown(resendSeconds);
      });
      if (resending) showMessage('Đã gửi lại mã OTP');
    } on ApiException catch (e) {
      if (!mounted) return;
      final wait = e.details['retryAfterSeconds'];
      if (wait is int) {
        // Mã vừa gửi vẫn dùng được nên cho sang bước nhập mã.
        setState(() {
          sentTo = address;
          startCountdown(wait);
        });
        showMessage(e.message);
      } else {
        setState(() => errorText = e.message);
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> resetPassword() async {
    if (loading || !resetKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      loading = true;
      errorText = null;
    });
    try {
      await api.resetPassword(sentTo!, code.text, password.text);
      if (!mounted) return;
      showMessage('Đã đổi mật khẩu. Vui lòng đăng nhập lại.');
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        passwordError = e.fields['newPassword'];
        if (passwordError == null) errorText = e.message;
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void changeEmail() {
    timer?.cancel();
    code.clear();
    setState(() {
      sentTo = null;
      secondsLeft = 0;
      errorText = null;
    });
  }

  Widget header(IconData icon, String title, String text) {
    return Column(
      children: [
        CircleAvatar(
          radius: 38,
          backgroundColor: const Color(0xFF59432C),
          child: Icon(icon, size: 42, color: AppTheme.gold),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 29, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            color: AppTheme.muted,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w500)),
  );

  Widget error() => errorText == null
      ? const SizedBox()
      : Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            errorText!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.danger, fontSize: 13),
          ),
        );

  Widget submitButton(String text, VoidCallback onPressed) => SizedBox(
    height: 50,
    child: ElevatedButton(
      onPressed: loading ? null : onPressed,
      child: loading
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : Text(
              text,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
            ),
    ),
  );

  // Bước 1: nhập email
  Widget emailForm() {
    return Form(
      key: emailKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header(
            Icons.lock_reset,
            'Quên mật khẩu?',
            'Nhập địa chỉ email đã đăng ký để nhận mã đặt lại mật khẩu.',
          ),
          label('Địa chỉ Email'),
          TextFormField(
            controller: email,
            enabled: !loading,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => sendCode(),
            validator: validateEmail,
            decoration: const InputDecoration(
              hintText: 'example@gmail.com',
              prefixIcon: Icon(Icons.email_outlined),
            ),
          ),
          error(),
          const SizedBox(height: 24),
          submitButton('GỬI MÃ OTP', sendCode),
          const SizedBox(height: 20),
          Divider(color: AppTheme.gold.withValues(alpha: 0.2)),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('Quay lại đăng nhập'),
          ),
        ],
      ),
    );
  }

  // Bước 2: nhập mã và mật khẩu mới
  Widget resetForm() {
    return Form(
      key: resetKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header(
            Icons.mark_email_read_outlined,
            'Đặt lại mật khẩu',
            'Mã gồm 6 số đã được gửi tới\n${maskEmail(sentTo!)}, '
                'có hiệu lực trong 5 phút.',
          ),
          if (AppConfig.isDemo)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text(
                'Chế độ demo: mã là ${DemoServer.demoOtp}',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
            ),
          label('Mã OTP'),
          TextFormField(
            controller: code,
            enabled: !loading,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            validator: (value) =>
                (value ?? '').length == 6 ? null : 'Vui lòng nhập đủ 6 số',
            decoration: const InputDecoration(
              hintText: 'Nhập 6 số',
              prefixIcon: Icon(Icons.pin_outlined),
            ),
          ),
          const SizedBox(height: 16),
          label('Mật khẩu mới'),
          TextFormField(
            controller: password,
            enabled: !loading,
            obscureText: hidePassword,
            textInputAction: TextInputAction.next,
            validator: validateNewPassword,
            forceErrorText: passwordError,
            onChanged: (_) {
              if (passwordError != null) setState(() => passwordError = null);
            },
            decoration: InputDecoration(
              hintText: '8–64 ký tự',
              errorMaxLines: 3,
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: hidePassword ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                icon: Icon(
                  hidePassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => hidePassword = !hidePassword),
              ),
            ),
          ),
          const SizedBox(height: 16),
          label('Xác nhận mật khẩu mới'),
          TextFormField(
            controller: confirmPassword,
            enabled: !loading,
            obscureText: hidePassword,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => resetPassword(),
            validator: (value) => validateConfirmPassword(value, password.text),
            decoration: const InputDecoration(
              hintText: 'Nhập lại mật khẩu mới',
              prefixIcon: Icon(Icons.lock_reset),
            ),
          ),
          error(),
          const SizedBox(height: 24),
          submitButton('ĐỔI MẬT KHẨU', resetPassword),
          const SizedBox(height: 12),
          TextButton(
            onPressed: secondsLeft > 0 || loading ? null : sendCode,
            child: Text(
              secondsLeft > 0 ? 'Gửi lại mã sau ${secondsLeft}s' : 'Gửi lại mã',
            ),
          ),
          TextButton(
            onPressed: loading ? null : changeEmail,
            child: const Text('Dùng email khác'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'CoTuong',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: GameBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Container(
                      width: 420,
                      padding: const EdgeInsets.all(30),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: const Color(0xFF806039)),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black38,
                            blurRadius: 35,
                            offset: Offset(0, 15),
                          ),
                        ],
                      ),
                      child: sentTo == null ? emailForm() : resetForm(),
                    ),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'CoTuong © 2026 • Tinh hoa kỳ đạo Việt',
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
