import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'auth_providers.dart';
import 'auth_repository.dart';
import 'register_page.dart';
import 'widgets/readflow_brand_logo.dart';

/// ReadFlow 登录页（严格对齐现代杂志精读风设计稿，零渐变、零技术文案）。
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    await ref
        .read(authControllerProvider.notifier)
        .login(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
  }

  void _openRegister() {
    ref.read(authControllerProvider.notifier).clearError();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const RegisterPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final authState = ref.watch(authControllerProvider);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Center(child: ReadFlowBrandLogo(size: 68)),
                    const SizedBox(height: 16),
                    Text(
                      'ReadFlow',
                      textAlign: TextAlign.center,
                      style: ReadFlowTypography.readerTitleStyle(
                        color: colors.inkPrimary,
                        fontSize: 32,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '英语精读 · 每天进步一点',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.inkSecondary,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 36),
                    TextFormField(
                      key: const Key('login_email_field'),
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const <String>[AutofillHints.email],
                      decoration: InputDecoration(
                        hintText: '请输入邮箱账号',
                        prefixIcon: Icon(
                          Icons.mail_outline_rounded,
                          color: colors.inkSecondary,
                          size: 20,
                        ),
                      ),
                      validator: (String? value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) {
                          return '请输入邮箱账号';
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
                    const SizedBox(height: 14),
                    TextFormField(
                      key: const Key('login_password_field'),
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const <String>[AutofillHints.password],
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        hintText: '请输入密码',
                        prefixIcon: Icon(
                          Icons.lock_outline_rounded,
                          color: colors.inkSecondary,
                          size: 20,
                        ),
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
                        if ((value ?? '').isEmpty) {
                          return '请输入密码';
                        }
                        return null;
                      },
                      onChanged: (_) => ref
                          .read(authControllerProvider.notifier)
                          .clearError(),
                    ),
                    if (authState.errorMessage != null) ...<Widget>[
                      const SizedBox(height: 12),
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
                    const SizedBox(height: 22),
                    FilledButton(
                      key: const Key('login_submit_button'),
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
                          : const Text('登录'),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          '还没有账号？',
                          style: TextStyle(
                            color: colors.inkSecondary,
                            fontSize: 14,
                          ),
                        ),
                        TextButton(
                          key: const Key('goto_register_button'),
                          onPressed: authState.isSubmitting
                              ? null
                              : _openRegister,
                          style: TextButton.styleFrom(
                            foregroundColor: colors.primary,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            '立即注册',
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
