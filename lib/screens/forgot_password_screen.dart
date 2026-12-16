
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState
    extends State<ForgotPasswordScreen> {
  final formKey = GlobalKey<FormState>();
  final emailController = TextEditingController();

  bool submitted = false;

  @override
  void dispose() {
    emailController.dispose();
    super.dispose();
  }

  // Gửi yêu cầu khôi phục mật khẩu (Demo)
  void resetPassword() {
    if (!formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();

    setState(() {
      submitted = true;
    });
  }

  // Giao diện nhập email
  Widget emailForm() {
    return Form(
      key: formKey,

      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [
          const CircleAvatar(
            radius: 38,
            backgroundColor: Color(0xFF59432C),

            child: Icon(
              Icons.lock_reset,
              size: 42,
              color: AppTheme.gold,
            ),
          ),

          const SizedBox(height: 24),

          const Text(
            'Quên mật khẩu?',
            textAlign: TextAlign.center,

            style: TextStyle(
              fontSize: 29,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          const Text(
            'Nhập địa chỉ email đã đăng ký để nhận '
            'hướng dẫn đặt lại mật khẩu.',
            textAlign: TextAlign.center,

            style: TextStyle(
              fontSize: 14,
              color: AppTheme.muted,
              height: 1.6,
            ),
          ),

          const SizedBox(height: 28),

          const Text(
            'Địa chỉ Email',

            style: TextStyle(
              fontWeight: FontWeight.w500,
            ),
          ),

          const SizedBox(height: 8),

          TextFormField(
            controller: emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,

            onFieldSubmitted: (_) => resetPassword(),

            decoration: const InputDecoration(
              hintText: 'example@gmail.com',

              prefixIcon: Icon(
                Icons.email_outlined,
              ),
            ),

            validator: (value) {
              final email = value?.trim() ?? '';

              if (email.isEmpty) {
                return 'Vui lòng nhập email';
              }

              final valid = RegExp(
                r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
              ).hasMatch(email);

              if (!valid) {
                return 'Email không hợp lệ';
              }

              return null;
            },
          ),

          const SizedBox(height: 24),

          SizedBox(
            height: 50,

            child: ElevatedButton.icon(
              onPressed: resetPassword,

              icon: const Icon(
                Icons.send_outlined,
                size: 20,
              ),

              label: const Text(
                'GỬI YÊU CẦU',

                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),

          Divider(
            color: AppTheme.gold.withValues(
              alpha: 0.2,
            ),
          ),

          const SizedBox(height: 8),

          TextButton.icon(
            onPressed: () => Navigator.pop(context),

            icon: const Icon(
              Icons.arrow_back_rounded,
              size: 18,
            ),

            label: const Text(
              'Quay lại đăng nhập',
            ),
          ),
        ],
      ),
    );
  }

  // Giao diện xác nhận yêu cầu
  Widget successForm() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,

      children: [
        const CircleAvatar(
          radius: 42,
          backgroundColor: Color(0xFF294D38),

          child: Icon(
            Icons.mark_email_read_outlined,
            size: 44,
            color: Colors.greenAccent,
          ),
        ),

        const SizedBox(height: 24),

        const Text(
          'Yêu cầu đã được ghi nhận',
          textAlign: TextAlign.center,

          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 14),

        const Text(
          'Địa chỉ email của bạn:',
          textAlign: TextAlign.center,

          style: TextStyle(
            color: AppTheme.muted,
          ),
        ),

        const SizedBox(height: 8),

        Text(
          emailController.text.trim(),
          textAlign: TextAlign.center,

          style: const TextStyle(
            color: AppTheme.gold,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),

        const SizedBox(height: 18),

        const Text(
          'Đây là giao diện mô phỏng. Email khôi phục '
          'mật khẩu sẽ được gửi khi hệ thống kết nối Backend.',
          textAlign: TextAlign.center,

          style: TextStyle(
            color: AppTheme.muted,
            height: 1.6,
            fontSize: 13,
          ),
        ),

        const SizedBox(height: 24),

        ElevatedButton(
          onPressed: () => Navigator.pop(context),

          child: const Text(
            'QUAY LẠI ĐĂNG NHẬP',
          ),
        ),

        const SizedBox(height: 12),

        TextButton(
          onPressed: () {
            setState(() {
              submitted = false;
            });
          },

          child: const Text(
            'Thay đổi địa chỉ email',
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'CoTuong',

          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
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

                        borderRadius:
                            BorderRadius.circular(22),

                        border: Border.all(
                          color: const Color(0xFF806039),
                        ),

                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black38,
                            blurRadius: 35,
                            offset: Offset(0, 15),
                          ),
                        ],
                      ),

                      child: submitted
                          ? successForm()
                          : emailForm(),
                    ),
                  ),
                ),
              ),

              const Padding(
                padding: EdgeInsets.all(16),

                child: Text(
                  'CoTuong © 2026 • Tinh hoa kỳ đạo Việt',

                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
