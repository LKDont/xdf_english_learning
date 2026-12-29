import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/db/seed_loader.dart';
import '../../core/mock/mock_token_service.dart';
import '../../core/utils/password_hasher.dart';

/// 鉴权业务异常。
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => 'AuthException: $message';
}

/// 当前已登录会话实体。
class AuthSession {
  const AuthSession({required this.user, required this.token});

  final UserRecord user;
  final String token;
}

/// 本地用户鉴权与 Token 持久化仓库（SQLite + SharedPreferences）。
class AuthRepository {
  AuthRepository({
    required this.db,
    required this.tokenService,
    Future<SharedPreferences> Function()? prefsFactory,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance,
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  static const String tokenPrefKey = 'readflow_auth_token';

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final AppDatabase db;
  final MockTokenService tokenService;
  final Future<SharedPreferences> Function() _prefsFactory;
  final Uuid _uuid;
  final DateTime Function() _clock;

  static bool isValidEmail(String email) {
    return _emailPattern.hasMatch(email.trim());
  }

  Future<SharedPreferences?> _tryGetPrefs() async {
    try {
      return await _prefsFactory();
    } on Object catch (error, stackTrace) {
      debugPrint(
        'AuthRepository: SharedPreferences unavailable ($error)\n$stackTrace',
      );
      return null;
    }
  }

  Future<void> _trySaveToken(String token) async {
    final prefs = await _tryGetPrefs();
    if (prefs == null) {
      return;
    }
    try {
      await prefs.setString(tokenPrefKey, token);
    } on Object catch (error, stackTrace) {
      debugPrint(
        'AuthRepository: Failed to persist token ($error)\n$stackTrace',
      );
    }
  }

  Future<void> _tryRemoveToken([SharedPreferences? existingPrefs]) async {
    final prefs = existingPrefs ?? await _tryGetPrefs();
    if (prefs == null) {
      return;
    }
    try {
      await prefs.remove(tokenPrefKey);
    } on Object catch (error, stackTrace) {
      debugPrint(
        'AuthRepository: Failed to remove token ($error)\n$stackTrace',
      );
    }
  }

  /// 冷启动初始化：先完成单事务幂等种子导入，再尝试从本地 KV 恢复登录态。
  Future<AuthSession?> restoreSession({AssetBundle? bundle}) async {
    final prefs = await _tryGetPrefs();
    await SeedLoader.ensureSeeded(db, prefs: prefs, bundle: bundle);

    final savedToken = prefs?.getString(tokenPrefKey);
    if (savedToken == null || savedToken.trim().isEmpty) {
      return null;
    }

    final verification = tokenService.verifyToken(savedToken, now: _clock());
    if (!verification.isValid) {
      await _tryRemoveToken(prefs);
      return null;
    }

    final userId = verification.claims!.sub;
    final user = await (db.select(
      db.users,
    )..where((tbl) => tbl.id.equals(userId))).getSingleOrNull();
    if (user == null) {
      await _tryRemoveToken(prefs);
      return null;
    }

    return AuthSession(user: user, token: savedToken);
  }

  /// 使用邮箱与密码校验本地账号并签发持久化 Token。
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (!isValidEmail(normalizedEmail)) {
      throw const AuthException('请输入有效的邮箱地址');
    }
    if (password.isEmpty) {
      throw const AuthException('请输入密码');
    }

    final user = await (db.select(
      db.users,
    )..where((tbl) => tbl.email.equals(normalizedEmail))).getSingleOrNull();
    if (user == null) {
      throw const AuthException('邮箱或密码错误');
    }

    final valid = PasswordHasher.verifyPassword(
      password: password,
      salt: user.salt,
      expectedHash: user.passwordHash,
    );
    if (!valid) {
      throw const AuthException('邮箱或密码错误');
    }

    final token = tokenService.issueToken(
      userId: user.id,
      email: user.email,
      now: _clock(),
    );
    await _trySaveToken(token);

    return AuthSession(user: user, token: token);
  }

  /// 注册新账号（加盐 SHA-256 入库）并自动签发登录 Token。
  Future<AuthSession> register({
    required String nickname,
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    final trimmedNickname = nickname.trim();
    final normalizedEmail = email.trim().toLowerCase();

    if (trimmedNickname.isEmpty) {
      throw const AuthException('请输入昵称');
    }
    if (!isValidEmail(normalizedEmail)) {
      throw const AuthException('请输入有效的邮箱地址');
    }
    if (password.length < 6) {
      throw const AuthException('密码长度至少为 6 位');
    }
    if (password != confirmPassword) {
      throw const AuthException('两次输入的密码不一致');
    }

    final now = _clock();
    final userId = _uuid.v4();
    final salt = PasswordHasher.generateSalt();
    final passwordHash = PasswordHasher.hashPassword(password, salt);
    final createdAt = now.millisecondsSinceEpoch;

    final user = UserRecord(
      id: userId,
      email: normalizedEmail,
      passwordHash: passwordHash,
      salt: salt,
      nickname: trimmedNickname,
      createdAt: createdAt,
    );

    // 预先签发 Token（纯计算无副作用），避免用户落库后因签发步骤异常留下脏数据。
    final token = tokenService.issueToken(
      userId: user.id,
      email: user.email,
      now: now,
    );

    try {
      await db.transaction(() async {
        final existing = await (db.select(
          db.users,
        )..where((tbl) => tbl.email.equals(normalizedEmail))).getSingleOrNull();
        if (existing != null) {
          throw const AuthException('该邮箱已被注册，请直接登录');
        }

        await db
            .into(db.users)
            .insert(
              UsersCompanion.insert(
                id: userId,
                email: normalizedEmail,
                passwordHash: passwordHash,
                salt: salt,
                nickname: trimmedNickname,
                createdAt: createdAt,
              ),
            );
      });
    } on AuthException {
      rethrow;
    } on Object catch (error) {
      final msg = error.toString().toLowerCase();
      if (msg.contains('unique') && msg.contains('users.email')) {
        throw const AuthException('该邮箱已被注册，请直接登录');
      }
      rethrow;
    }

    await _trySaveToken(token);

    return AuthSession(user: user, token: token);
  }

  /// 退出登录：仅清理持久化 Token，完整保留用户本地学习数据。
  Future<void> logout() async {
    await _tryRemoveToken();
  }
}
