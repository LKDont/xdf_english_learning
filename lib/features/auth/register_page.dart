import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'auth_providers.dart';
import 'auth_repository.dart';

/// ReadFlow 注册页（严格对齐设计稿，简洁纯净，无底层技术文案）。
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nicknameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _nicknameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final succeeded = await ref
        .read(authControllerProvider.notifier)
        .register(
          nickname: _nicknameController.text.trim(),
          email: _emailController.text.trim(),
          password: _passwordController.text,
          confirmPassword: _confirmPasswordController.text,
        );
    if (succeeded && mounted) {
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final authState = ref.watch(authControllerProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回登录',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            ref.read(authControllerProvider.notifier).clearError();
            Navigator.of(context).maybePop();
          },
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '创建 ReadFlow 账号',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: colors.inkPrimary,
                          ),
                    ),
                    const SizedBox(height: 24),
                    _FieldLabel(label: '昵称', color: colors.inkPrimary),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('register_nickname_field'),
                      controller: _nicknameController,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(hintText: '请输入你的昵称'),
                      validator: (String? value) {
                        if ((value?.trim() ?? '').isEmpty) {
                          return '请输入昵称';
                        }
                        return null;
                      },
                      onChanged: (_) => ref
                          .read(authControllerProvider.notifier)
                          .clearError(),
                    ),
                    const SizedBox(height: 16),
                    _FieldLabel(label: '邮箱账号', color: colors.inkPrimary),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('register_email_field'),
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(hintText: '请输入邮箱地址'),
                      validator: (String? value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) {
                          return '请输入邮箱地址';
                        }
                        if (!AuthRepository.isValidEmail(text)) {
                          return '请输入有效的邮箱格式';
                        }
                        return null;
                      },
                      onChanged: (_) => ref
                          .read(authControllerProvider.notifier)
                          .clearError(),
                    ),
                    const SizedBox(height: 16),
                    _FieldLabel(label: '设置密码', color: colors.inkPrimary),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('register_password_field'),
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        hintText: '至少 6 位密码',
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: colors.inkSecondary,
                            size: 20,
                          ),
                        ),
                      ),
                      validator: (String? value) {
                        if ((value ?? '').length < 6) {
                          return '密码长度至少为 6 位';
                        }
                        return null;
                      },
                      onChanged: (_) => ref
                          .read(authControllerProvider.notifier)
                          .clearError(),
                    ),
                    const SizedBox(height: 16),
                    _FieldLabel(label: '确认密码', color: colors.inkPrimary),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('register_confirm_password_field'),
                      controller: _confirmPasswordController,
                      obscureText: _obscureConfirmPassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        hintText: '请再次输入密码',
                        suffixIcon: IconButton(
                          tooltip: _obscureConfirmPassword ? '显示密码' : '隐藏密码',
                          onPressed: () {
                            setState(() {
                              _obscureConfirmPassword =
                                  !_obscureConfirmPassword;
                            });
                          },
                          icon: Icon(
                            _obscureConfirmPassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: colors.inkSecondary,
                            size: 20,
                          ),
                        ),
                      ),
                      validator: (String? value) {
                        if (value != _passwordController.text) {
                          return '两次输入的密码不一致';
                        }
                        return null;
                      },
                      onChanged: (_) => ref
                          .read(authControllerProvider.notifier)
                          .clearError(),
                    ),
                    if (authState.errorMessage != null) ...<Widget>[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD64545)
                              .withValues(alpha: 0.08),
                          borderRadius: ReadFlowRadius.controlBorderRadius,
                          border: Border.all(
                            color: const Color(0xFFD64545)
                                .withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          authState.errorMessage!,
                          style: const TextStyle(
                            color: Color(0xFFD64545),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('register_submit_button'),
                      onPressed: authState.isSubmitting ? null : _submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      child: authState.isSubmitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('注册并登录'),
                    ),
                    const SizedBox(height: 28),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          '已有账号？',
                          style: TextStyle(
                            color: colors.inkSecondary,
                            fontSize: 14,
                          ),
                        ),
                        TextButton(
                          key: const Key('back_to_login_button'),
                          onPressed: authState.isSubmitting
                              ? null
                              : () {
                                  ref
                                      .read(authControllerProvider.notifier)
                                      .clearError();
                                  Navigator.of(context).maybePop();
                                },
                          style: TextButton.styleFrom(
                            foregroundColor: colors.primary,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            '直接登录',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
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

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
    );
  }
}
