import 'package:material_ui/material_ui.dart';

import '../services/app_services.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import '../widgets/avatar_picker.dart';
import 'otp_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  // Cùng quy tắc với máy chủ (RegistrationService).
  static final usernameRule = RegExp(r'^[A-Za-z0-9_]{6,30}$');
  static final passwordRules = [
    RegExp(r'\p{Lu}', unicode: true),
    RegExp(r'\p{Ll}', unicode: true),
    RegExp(r'[0-9]'),
    RegExp(r'[^\p{L}\p{N}\s]', unicode: true),
  ];

  /// Các trường có ô nhập để gắn lỗi máy chủ.
  static const inputFields = {
    'fullName',
    'email',
    'username',
    'password',
    'confirmPassword',
  };

  final formKey = GlobalKey<FormState>();

  final fullName = TextEditingController();
  final email = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();

  bool hidePassword = true;
  bool hideConfirm = true;
  bool agreed = false;

  bool loading = false;
  bool submitted = false;
  String? avatar;

  // Lỗi máy chủ trả về cho từng trường, xóa khi người dùng sửa trường đó
  Map<String, String> serverErrors = {};

  void clearServerError(String field) {
    if (serverErrors.remove(field) != null) setState(() {});
  }

  void showError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // Lỗi nào thuộc ô nhập thì hiện ngay dưới ô, còn lại hiện ở thanh thông báo.
  void showServerErrors(ApiException error) {
    setState(() => serverErrors = Map.of(error.fields));
    final others = [
      for (final e in error.fields.entries)
        if (!inputFields.contains(e.key)) e.value,
    ];
    if (error.fields.isEmpty) {
      showError(error.message);
    } else if (others.isNotEmpty) {
      showError(others.join('\n'));
    }
  }

  // Gửi đăng ký rồi chuyển sang bước nhập OTP
  Future<void> register() async {
    if (loading) return;
    setState(() => submitted = true);
    if (!formKey.currentState!.validate()) return;

    if (!agreed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Vui lòng đồng ý với điều khoản sử dụng.'),
        ),
      );

      return;
    }

    setState(() => loading = true);
    final address = email.text.trim();
    String? sendError;
    try {
      await AppServices.instance.auth.api.register(
        RegisterData(
          fullName: fullName.text.trim(),
          email: address,
          username: username.text.trim(),
          password: password.text,
          confirmPassword: confirmPassword.text,
          acceptedTerms: agreed,
          avatar: avatar,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'EMAIL_SEND_FAILED' &&
          e.details['accountCreated'] == true) {
        // Tài khoản đã tạo, chỉ chưa gửi được thư: sang màn OTP để gửi lại.
        sendError = e.message;
      } else {
        showServerErrors(e);
        return;
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => OtpScreen(
          email: address,
          initialError: sendError,
          canResendNow: sendError != null,
        ),
      ),
    );
  }

  @override
  void dispose() {
    fullName.dispose();
    email.dispose();
    username.dispose();
    password.dispose();
    confirmPassword.dispose();

    super.dispose();
  }

  // Logo và nội dung giới thiệu
  Widget introduction() {
    return const Column(
      mainAxisSize: MainAxisSize.min,

      children: [
        GameCrest(),

        SizedBox(height: 28),

        Text(
          'Khởi đầu hành trình\nkỳ thủ của bạn',
          textAlign: TextAlign.center,

          style: TextStyle(
            fontFamily: 'Georgia',
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: AppTheme.gold,
            height: 1.5,
          ),
        ),

        SizedBox(height: 16),

        Text(
          'Kết nối bạn bè, so tài chiến thuật\n'
          'và khám phá những thế cờ mới.',
          textAlign: TextAlign.center,

          style: TextStyle(color: AppTheme.muted, fontSize: 15, height: 1.7),
        ),

        SizedBox(height: 26),

        Icon(Icons.emoji_events_outlined, color: AppTheme.gold, size: 38),

        SizedBox(height: 10),

        Text(
          'Mỗi nước đi là một cơ hội',
          style: TextStyle(color: AppTheme.muted, fontSize: 13),
        ),
      ],
    );
  }

  // Thành phần nhập dữ liệu dùng chung
  Widget buildField({
    required String label,
    required String hint,
    required TextEditingController controller,
    required IconData icon,
    required String? Function(String?) validator,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboardType,
    TextInputAction action = TextInputAction.next,
    void Function(String)? onSubmitted,
    void Function(String)? onChanged,
    String? serverError,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),

        const SizedBox(height: 7),

        TextFormField(
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboardType,
          textInputAction: action,
          validator: validator,
          onFieldSubmitted: onSubmitted,
          onChanged: onChanged,
          forceErrorText: serverError,

          decoration: InputDecoration(
            hintText: hint,
            errorMaxLines: 3,
            prefixIcon: Icon(icon, size: 21),
            suffixIcon: suffix,

            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
          ),
        ),
      ],
    );
  }

  // Khung đăng ký tài khoản
  Widget registerForm() {
    return Container(
      width: 440,
      padding: const EdgeInsets.all(26),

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

      child: Form(
        key: formKey,
        autovalidateMode: submitted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,

        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: [
            const Text(
              'GIA NHẬP CỘNG ĐỒNG',

              style: TextStyle(
                color: AppTheme.gold,
                fontSize: 11,
                letterSpacing: 2.5,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 8),

            const Text(
              'Tạo tài khoản',

              style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 6),

            const Text(
              'Trở thành kỳ thủ CoTuong ngay hôm nay.',

              style: TextStyle(color: AppTheme.muted, fontSize: 13),
            ),

            const SizedBox(height: 18),

            AvatarPicker(
              name: fullName,
              value: avatar,
              onChanged: (value) => setState(() => avatar = value),
              onError: showError,
            ),

            const SizedBox(height: 18),

            // Họ và tên
            buildField(
              label: 'Họ và tên',
              hint: 'Nhập họ và tên',
              controller: fullName,
              icon: Icons.badge_outlined,
              onChanged: (_) => clearServerError('fullName'),
              serverError: serverErrors['fullName'],

              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Vui lòng nhập họ và tên';
                }

                return null;
              },
            ),

            const SizedBox(height: 13),

            // Email
            buildField(
              label: 'Email',
              hint: 'example@gmail.com',
              controller: email,
              icon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => clearServerError('email'),
              serverError: serverErrors['email'],

              validator: (value) {
                final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                    .hasMatch(value?.trim() ?? '');

                if (!valid) {
                  return 'Email không hợp lệ';
                }

                return null;
              },
            ),

            const SizedBox(height: 13),

            // Tên tài khoản
            buildField(
              label: 'Tên tài khoản',
              hint: 'Nhập tên tài khoản',
              controller: username,
              icon: Icons.person_outline,
              onChanged: (_) => clearServerError('username'),
              serverError: serverErrors['username'],

              validator: (value) {
                if (!usernameRule.hasMatch((value ?? '').trim())) {
                  return 'Tên tài khoản 6–30 ký tự: chữ không dấu, số, dấu _';
                }

                return null;
              },
            ),

            const SizedBox(height: 13),

            // Mật khẩu
            buildField(
              label: 'Mật khẩu',
              hint: '8–64 ký tự',
              controller: password,
              icon: Icons.lock_outline,
              obscure: hidePassword,
              onChanged: (_) {
                clearServerError('password');
                clearServerError('confirmPassword');
              },
              serverError: serverErrors['password'],

              suffix: IconButton(
                tooltip: hidePassword ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',

                icon: Icon(
                  hidePassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),

                onPressed: () {
                  setState(() {
                    hidePassword = !hidePassword;
                  });
                },
              ),

              validator: (value) {
                final text = value ?? '';
                if (text.length < 8 ||
                    text.length > 64 ||
                    !passwordRules.every((rule) => rule.hasMatch(text))) {
                  return 'Mật khẩu 8–64 ký tự, có chữ hoa, chữ thường, '
                      'số và ký tự đặc biệt';
                }

                return null;
              },
            ),

            const SizedBox(height: 13),

            // Xác nhận mật khẩu
            buildField(
              label: 'Xác nhận mật khẩu',
              hint: 'Nhập lại mật khẩu',
              controller: confirmPassword,
              icon: Icons.lock_reset,
              obscure: hideConfirm,
              action: TextInputAction.done,
              onSubmitted: (_) => register(),
              onChanged: (_) => clearServerError('confirmPassword'),
              serverError: serverErrors['confirmPassword'],

              suffix: IconButton(
                tooltip: hideConfirm ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',

                icon: Icon(
                  hideConfirm
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),

                onPressed: () {
                  setState(() {
                    hideConfirm = !hideConfirm;
                  });
                },
              ),

              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Vui lòng xác nhận mật khẩu';
                }

                if (value != password.text) {
                  return 'Mật khẩu xác nhận không khớp';
                }

                return null;
              },
            ),

            const SizedBox(height: 8),

            // Điều khoản sử dụng
            Row(
              children: [
                Checkbox(
                  value: agreed,
                  activeColor: AppTheme.gold,

                  onChanged: (value) {
                    setState(() {
                      agreed = value ?? false;
                    });
                  },
                ),

                const Expanded(
                  child: Text(
                    'Tôi đồng ý với điều khoản sử dụng',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Nút đăng ký
            SizedBox(
              height: 48,

              child: ElevatedButton(
                onPressed: loading ? null : register,

                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,

                        children: [
                          Icon(Icons.person_add_alt_1, size: 20),

                          SizedBox(width: 10),

                          Text(
                            'TẠO TÀI KHOẢN',

                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                        ],
                      ),
              ),
            ),

            const SizedBox(height: 14),

            Divider(color: AppTheme.gold.withValues(alpha: 0.2)),

            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,

              children: [
                const Text(
                  'Đã có tài khoản?',
                  style: TextStyle(color: AppTheme.muted, fontSize: 13),
                ),

                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                  },

                  child: const Text(
                    'Đăng nhập',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Bố cục toàn bộ giao diện
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GameBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 12,
                ),

                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Quay lại đăng nhập',

                      onPressed: () {
                        Navigator.pop(context);
                      },

                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: AppTheme.gold,
                      ),
                    ),

                    const SizedBox(width: 10),

                    const Text(
                      'CoTuong',

                      style: TextStyle(
                        color: AppTheme.gold,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final desktop = constraints.maxWidth >= 900;

                    return Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),

                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1100),

                          child: desktop
                              ? Row(
                                  children: [
                                    Expanded(child: introduction()),

                                    const SizedBox(width: 60),

                                    registerForm(),
                                  ],
                                )
                              : Column(
                                  children: [
                                    introduction(),

                                    const SizedBox(height: 28),

                                    registerForm(),
                                  ],
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              const Padding(
                padding: EdgeInsets.all(12),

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
