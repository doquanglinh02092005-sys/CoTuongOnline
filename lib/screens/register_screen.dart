import 'package:material_ui/material_ui.dart';

import '../services/account_rules.dart';
import '../services/app_services.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import '../widgets/avatar_picker.dart';
import '../widgets/birth_date_field.dart';
import 'otp_screen.dart';
import 'profile_screen.dart' show genderLabels, normalizePhone, validatePhone;

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  /// Các trường có ô nhập để gắn lỗi máy chủ.
  static const inputFields = {
    'fullName',
    'email',
    'username',
    'password',
    'confirmPassword',
    'phone',
    'birthDate',
  };

  final formKey = GlobalKey<FormState>();

  final fullName = TextEditingController();
  final email = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();
  final phone = TextEditingController();
  final birthDate = TextEditingController();
  String? gender;

  bool hidePassword = true;
  bool hideConfirm = true;
  bool agreed = false;

  bool loading = false;
  String? avatar;

  /// Phần không bắt buộc mặc định thu gọn.
  bool showOptional = false;

  /// Các ô đã rời khỏi ít nhất một lần, từ đó mới báo lỗi.
  final touched = <TextEditingController>{};

  late final inputs = [
    fullName,
    email,
    username,
    password,
    confirmPassword,
    phone,
    birthDate,
  ];

  /// Đủ 5 trường bắt buộc hợp lệ và đã đồng ý điều khoản.
  bool get canSubmit =>
      agreed &&
      validateFullName(fullName.text) == null &&
      validateEmail(email.text) == null &&
      validateUsername(username.text) == null &&
      validateNewPassword(password.text) == null &&
      validateConfirmPassword(confirmPassword.text, password.text) == null;

  @override
  void initState() {
    super.initState();
    for (final input in inputs) {
      input.addListener(onInput);
    }
  }

  // Mỗi lần gõ thì xét lại nút Đăng ký và ô xác nhận mật khẩu.
  void onInput() => setState(() {});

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
    setState(() {
      serverErrors = Map.of(error.fields);
      if (error.fields.keys.any({'phone', 'birthDate'}.contains)) {
        showOptional = true;
      }
    });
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

  void showTerms() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Điều khoản sử dụng'),
        content: const SingleChildScrollView(
          child: Text(
            '1. Mỗi người dùng tự giữ bí mật mật khẩu và chịu trách nhiệm với '
            'tài khoản của mình.\n\n'
            '2. Chơi trung thực, không dùng phần mềm hỗ trợ trong ván đấu với '
            'người khác.\n\n'
            '3. Không dùng lời lẽ xúc phạm khi chat hoặc gọi thoại, video.\n\n'
            '4. Email chỉ dùng để xác thực và khôi phục tài khoản.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  // Gửi đăng ký rồi chuyển sang bước nhập OTP
  Future<void> register() async {
    if (loading || !canSubmit) return;
    if (!formKey.currentState!.validate()) {
      // Các ô bắt buộc đã đúng, nên lỗi nằm ở phần không bắt buộc.
      setState(() => showOptional = true);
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
          phone: normalizePhone(phone.text),
          birthDate: parseDate(birthDate.text),
          gender: gender,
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
    phone.dispose();
    birthDate.dispose();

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
    bool required = true,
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
          required ? '$label *' : label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),

        const SizedBox(height: 7),

        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) {
            if (!focused) setState(() => touched.add(controller));
          },
          child: TextFormField(
            controller: controller,
            obscureText: obscure,
            keyboardType: keyboardType,
            textInputAction: action,
            validator: validator,
            onFieldSubmitted: onSubmitted,
            onChanged: onChanged,
            forceErrorText:
                serverError ??
                (touched.contains(controller)
                    ? validator(controller.text)
                    : null),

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
              label: 'Họ tên',
              hint: 'Nhập họ tên',
              controller: fullName,
              icon: Icons.badge_outlined,
              onChanged: (_) => clearServerError('fullName'),
              serverError: serverErrors['fullName'],

              validator: validateFullName,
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

              validator: validateEmail,
            ),

            const SizedBox(height: 13),

            // Tên tài khoản
            buildField(
              label: 'Tên đăng nhập',
              hint: 'Nhập tên đăng nhập',
              controller: username,
              icon: Icons.person_outline,
              onChanged: (_) => clearServerError('username'),
              serverError: serverErrors['username'],

              validator: validateUsername,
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

              validator: validateNewPassword,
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

              validator: (value) =>
                  validateConfirmPassword(value, password.text),
            ),

            const SizedBox(height: 18),

            TextButton.icon(
              onPressed: () => setState(() => showOptional = !showOptional),
              icon: Icon(showOptional ? Icons.expand_less : Icons.expand_more),
              label: const Text('Thông tin thêm (không bắt buộc)'),
            ),

            // Thu gọn vẫn giữ nội dung đã nhập.
            Visibility(
              visible: showOptional,
              maintainState: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 13),

                  // Số điện thoại
                  buildField(
                    label: 'Số điện thoại',
                    required: false,
                    hint: 'Ví dụ: 0912345678',
                    controller: phone,
                    icon: Icons.phone_outlined,
                    keyboardType: TextInputType.phone,
                    onChanged: (_) => clearServerError('phone'),
                    serverError: serverErrors['phone'],
                    validator: validatePhone,
                  ),

                  const SizedBox(height: 13),

                  const Text(
                    'Ngày sinh',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),

                  const SizedBox(height: 7),

                  BirthDateField(
                    controller: birthDate,
                    serverError: serverErrors['birthDate'],
                    onChanged: () => clearServerError('birthDate'),
                  ),

                  const SizedBox(height: 13),

                  const Text(
                    'Giới tính',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),

                  const SizedBox(height: 7),

                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      for (final MapEntry(:key, :value) in genderLabels.entries)
                        ChoiceChip(
                          label: Text(value),
                          selected: gender == key,
                          // Bấm lại vào mục đang chọn để bỏ chọn.
                          onSelected: (on) =>
                              setState(() => gender = on ? key : null),
                        ),
                    ],
                  ),
                ],
              ),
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
                TextButton(onPressed: showTerms, child: const Text('Xem')),
              ],
            ),

            const SizedBox(height: 10),

            // Nút đăng ký
            SizedBox(
              height: 48,

              child: ElevatedButton(
                onPressed: loading || !canSubmit ? null : register,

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
                            'ĐĂNG KÝ',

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
