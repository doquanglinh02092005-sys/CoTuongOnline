import 'package:material_ui/material_ui.dart';

import '../services/app_config.dart';
import '../services/app_services.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import 'forgot_password_screen.dart';
import 'otp_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final formKey = GlobalKey<FormState>();

  final username = TextEditingController();
  final password = TextEditingController();

  bool hidePassword = true;
  bool remember = false;
  bool loading = false;
  String? errorText = AppServices.instance.auth.expiredMessage;

  /// Email chờ kích hoạt, để hiện liên kết sang trang nhập OTP.
  String? activationEmail;

  // Đăng nhập; thành công thì AuthGuard tự chuyển sang trang chủ
  Future<void> login() async {
    if (loading || !formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() {
      loading = true;
      errorText = null;
      activationEmail = null;
    });

    try {
      await AppServices.instance.auth.login(
        username.text.trim(),
        password.text,
        remember: remember,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      final email = e.details['email'];
      setState(() {
        errorText = messageFor(e);
        if (e.code == 'ACCOUNT_NOT_ACTIVATED' && email is String) {
          activationEmail = email;
        }
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// Câu báo lỗi theo từng tình huống máy chủ trả về.
  static String messageFor(ApiException e) {
    final wait = e.details['retryAfterSeconds'];
    if (e.status == 429 && wait is num) {
      final minutes = (wait / 60).ceil();
      return 'Bạn đã nhập sai 5 lần. Thử lại sau $minutes phút.';
    }
    return switch (e.code) {
      'INVALID_CREDENTIALS' => 'Tên đăng nhập hoặc mật khẩu không đúng.',
      'ACCOUNT_NOT_ACTIVATED' =>
        'Tài khoản chưa được xác thực. Nhập mã OTP để kích hoạt.',
      'ACCOUNT_LOCKED' ||
      'ACCOUNT_SUSPENDED' ||
      'ACCOUNT_BANNED' => 'Tài khoản đang bị khóa.',
      _ => e.message,
    };
  }

  // Đúng mật khẩu nhưng chưa kích hoạt thì sang màn nhập OTP
  void openActivation(String email) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OtpScreen(email: email, canResendNow: true),
      ),
    );
  }

  // Thông báo sai thông tin đăng nhập
  Widget errorBanner(String message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(12),

      decoration: BoxDecoration(
        color: const Color(0xFF4A2320),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.danger),
      ),

      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppTheme.danger, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message, style: const TextStyle(fontSize: 13)),
                if (activationEmail case final email?)
                  TextButton(
                    onPressed: () => openActivation(email),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 36),
                    ),
                    child: const Text('Nhập mã OTP'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Chuyển sang màn hình quên mật khẩu
  void forgotPassword() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ForgotPasswordScreen()),
    );
  }

  @override
  void dispose() {
    username.dispose();
    password.dispose();
    super.dispose();
  }

  // Khu vực logo và giới thiệu
  Widget introduction() {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GameCrest(),

        SizedBox(height: 30),

        Text(
          'Một bàn cờ.\nVạn chiến thuật.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Georgia',
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: AppTheme.gold,
            height: 1.5,
          ),
        ),

        SizedBox(height: 16),

        Text(
          'Khám phá tinh hoa cờ tướng,\n'
          'kết nối kỳ thủ và chinh phục thử thách.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: AppTheme.muted, height: 1.7),
        ),

        SizedBox(height: 28),

        Wrap(
          alignment: WrapAlignment.center,
          spacing: 22,
          runSpacing: 14,
          children: [
            FeatureItem(icon: Icons.people_outline, label: 'Hai người chơi'),

            FeatureItem(icon: Icons.public, label: 'Chơi Online'),

            FeatureItem(icon: Icons.grid_on, label: 'Xếp quân'),
          ],
        ),
      ],
    );
  }

  // Khung đăng nhập
  Widget loginForm() {
    return Container(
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

      child: Form(
        key: formKey,

        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: [
            const Text(
              'CHÀO MỪNG KỲ THỦ',
              style: TextStyle(
                color: AppTheme.gold,
                fontSize: 11,
                letterSpacing: 2.5,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 10),

            const Text(
              'Đăng nhập',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 8),

            const Text(
              'Tiếp tục hành trình chinh phục kỳ đạo.',
              style: TextStyle(color: AppTheme.muted, fontSize: 14),
            ),

            const SizedBox(height: 26),

            if (errorText != null) errorBanner(errorText!),

            // Tên tài khoản
            const Text(
              'Tên đăng nhập hoặc email',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),

            const SizedBox(height: 8),

            TextFormField(
              controller: username,
              textInputAction: TextInputAction.next,

              decoration: const InputDecoration(
                hintText: 'Nhập tên đăng nhập hoặc email',
                prefixIcon: Icon(Icons.person_outline),
              ),

              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Vui lòng nhập tên đăng nhập hoặc email.';
                }

                return null;
              },
            ),

            const SizedBox(height: 18),

            // Mật khẩu
            const Text(
              'Mật khẩu',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),

            const SizedBox(height: 8),

            TextFormField(
              controller: password,
              obscureText: hidePassword,
              textInputAction: TextInputAction.done,

              onFieldSubmitted: (_) => login(),

              decoration: InputDecoration(
                hintText: 'Nhập mật khẩu',

                prefixIcon: const Icon(Icons.lock_outline),

                suffixIcon: IconButton(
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
              ),

              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Vui lòng nhập mật khẩu.';
                }

                return null;
              },
            ),

            const SizedBox(height: 10),

            // Ghi nhớ và quên mật khẩu
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,

              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,

                  children: [
                    Checkbox(
                      value: remember,
                      activeColor: AppTheme.gold,

                      onChanged: (value) {
                        setState(() {
                          remember = value ?? false;
                        });
                      },
                    ),

                    const Text(
                      'Ghi nhớ đăng nhập',
                      style: TextStyle(fontSize: 13),
                    ),
                  ],
                ),

                // Nút quên mật khẩu
                TextButton(
                  onPressed: forgotPassword,

                  child: const Text(
                    'Quên mật khẩu?',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Nút đăng nhập
            SizedBox(
              height: 50,

              child: ElevatedButton(
                onPressed: loading ? null : login,

                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,

                        children: [
                          Text(
                            'ĐĂNG NHẬP',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),

                          SizedBox(width: 12),

                          Icon(Icons.arrow_forward_rounded, size: 19),
                        ],
                      ),
              ),
            ),

            if (AppConfig.isDemo) ...[
              const SizedBox(height: 14),
              const Text(
                'Chế độ demo: tài khoản linh, mật khẩu 123456',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
            ],

            const SizedBox(height: 20),

            Divider(color: AppTheme.gold.withValues(alpha: 0.2)),

            const SizedBox(height: 12),

            const Text(
              'Bạn chưa có tài khoản?',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.muted, fontSize: 13),
            ),

            const SizedBox(height: 12),

            // Nút tạo tài khoản mới
            SizedBox(
              height: 46,

              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.gold,

                  side: const BorderSide(color: Color(0xFF947344)),

                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),

                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const RegisterScreen()),
                  );
                },

                child: const Text(
                  'Tạo tài khoản mới',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Bố cục toàn bộ trang đăng nhập
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GameBackground(
        child: SafeArea(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 32, vertical: 18),

                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, color: AppTheme.gold, size: 24),

                    SizedBox(width: 10),

                    Text(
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

                                    const SizedBox(width: 70),

                                    loginForm(),
                                  ],
                                )
                              : Column(
                                  children: [
                                    introduction(),

                                    const SizedBox(height: 30),

                                    loginForm(),
                                  ],
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              const Padding(
                padding: EdgeInsets.all(16),

                child: Text(
                  'CoTuong © 2026  •  Tinh hoa kỳ đạo Việt',
                  textAlign: TextAlign.center,

                  style: TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Biểu tượng giới thiệu chế độ chơi
class FeatureItem extends StatelessWidget {
  final IconData icon;
  final String label;

  const FeatureItem({super.key, required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,

      children: [
        Icon(icon, color: AppTheme.gold, size: 25),

        const SizedBox(height: 8),

        Text(
          label,
          style: const TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
      ],
    );
  }
}
