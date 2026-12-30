import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/db/app_database.dart';
import '../../core/db/seed_loader.dart';
import '../../core/mock/mock_remote_client.dart';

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

class _DecodedJwtPayload {
  const _DecodedJwtPayload({required this.sub, required this.exp});

  final String sub;
  final int exp;
}

/// 用户鉴权与会话仓库：
/// - 登录 / 注册 / 在线会话校验统一通过 [RemoteDataSource] 接口完成（切换真实后端无需改本类）；
/// - 本地 SQLite 仅缓存用户公开资料快照、SharedPreferences 持久化 Token，用于离线冷启动快速恢复。
class AuthRepository {
  AuthRepository({
    required this.db,
    required this.remote,
    Future<SharedPreferences> Function()? prefsFactory,
    DateTime Function()? clock,
  }) : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance,
       _clock = clock ?? DateTime.now;

  static const String tokenPrefKey = 'readflow_auth_token';

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final AppDatabase db;
  final RemoteDataSource remote;
  final Future<SharedPreferences> Function() _prefsFactory;
  final DateTime Function() _clock;

  static bool isValidEmail(String email) {
    return _emailPattern.hasMatch(email.trim());
  }

  /// 纯客户端解析标准 3 段 JWT 载荷中的 `sub` 与 `exp`（不依赖服务端密钥，离线时用于校验基本格式与有效期）。
  static _DecodedJwtPayload? _decodeJwtPayload(String rawToken) {
    final clean = rawToken.trim().startsWith('Bearer ')
        ? rawToken.trim().substring(7).trim()
        : rawToken.trim();
    final parts = clean.split('.');
    if (parts.length != 3 || parts.any((String p) => p.isEmpty)) {
      return null;
    }
    try {
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final map = jsonDecode(decoded);
      if (map is! Map<String, dynamic>) {
        return null;
      }
      final sub = map['sub'];
      final exp = map['exp'];
      if (sub is! String || sub.isEmpty || exp is! int) {
        return null;
      }
      return _DecodedJwtPayload(sub: sub, exp: exp);
    } on Object {
      return null;
    }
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

  /// 将远端返回的用户公开资料缓存到本地 SQLite（不覆盖既有 Mock 凭证字段），支撑离线冷启动恢复。
  Future<UserRecord> _cacheUserProfile(RemoteUserProfile profile) async {
    final existing = await (db.select(
      db.users,
    )..where((tbl) => tbl.id.equals(profile.id))).getSingleOrNull();
    if (existing != null) {
      if (existing.nickname != profile.nickname ||
          existing.email != profile.email) {
        await (db.update(
          db.users,
        )..where((tbl) => tbl.id.equals(profile.id))).write(
          UsersCompanion(
            email: Value<String>(profile.email),
            nickname: Value<String>(profile.nickname),
          ),
        );
      }
      return existing.copyWith(
        email: profile.email,
        nickname: profile.nickname,
      );
    }

    await db
        .into(db.users)
        .insert(
          UsersCompanion.insert(
            id: profile.id,
            email: profile.email,
            passwordHash: '',
            salt: '',
            nickname: profile.nickname,
            createdAt: profile.createdAt,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    return (await (db.select(
          db.users,
        )..where((tbl) => tbl.id.equals(profile.id))).getSingleOrNull()) ??
        UserRecord(
          id: profile.id,
          email: profile.email,
          passwordHash: '',
          salt: '',
          nickname: profile.nickname,
          createdAt: profile.createdAt,
        );
  }

  /// 冷启动初始化：先完成单事务幂等种子导入，再优先在线校验远端会话、离线降级本地缓存恢复登录态。
  Future<AuthSession?> restoreSession({
    bool isOffline = false,
    AssetBundle? bundle,
  }) async {
    final prefs = await _tryGetPrefs();
    await SeedLoader.ensureSeeded(db, prefs: prefs, bundle: bundle);

    final savedToken = prefs?.getString(tokenPrefKey);
    if (savedToken == null || savedToken.trim().isEmpty) {
      return null;
    }

    final payload = _decodeJwtPayload(savedToken);
    final nowSec = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    if (payload == null || nowSec > payload.exp) {
      await _tryRemoveToken(prefs);
      return null;
    }

    if (!isOffline) {
      try {
        final remoteProfile = await remote.fetchCurrentUser(token: savedToken);
        final cachedUser = await _cacheUserProfile(remoteProfile);
        return AuthSession(user: cachedUser, token: savedToken);
      } on UnauthorizedException {
        await _tryRemoveToken(prefs);
        return null;
      } on OfflineNetworkException {
        // 网络不可用时无缝降级至本地离线会话恢复
      }
    }

    final cachedUser = await (db.select(
      db.users,
    )..where((tbl) => tbl.id.equals(payload.sub))).getSingleOrNull();
    if (cachedUser == null) {
      return null;
    }
    return AuthSession(user: cachedUser, token: savedToken);
  }

  /// 通过远端接口校验邮箱密码并缓存会话与 Token。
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

    final RemoteAuthResponse response;
    try {
      response = await remote.login(email: normalizedEmail, password: password);
    } on RemoteAuthException catch (e) {
      throw AuthException(e.message);
    } on OfflineNetworkException {
      throw const AuthException('当前处于离线模式，请联网后登录');
    }

    final cachedUser = await _cacheUserProfile(response.user);
    await _trySaveToken(response.token);
    return AuthSession(user: cachedUser, token: response.token);
  }

  /// 通过远端接口注册新账号并自动缓存会话与 Token。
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

    final RemoteAuthResponse response;
    try {
      response = await remote.register(
        nickname: trimmedNickname,
        email: normalizedEmail,
        password: password,
      );
    } on RemoteAuthException catch (e) {
      throw AuthException(e.message);
    } on OfflineNetworkException {
      throw const AuthException('当前处于离线模式，请联网后注册');
    }

    final cachedUser = await _cacheUserProfile(response.user);
    await _trySaveToken(response.token);
    return AuthSession(user: cachedUser, token: response.token);
  }

  /// 退出登录：仅清理持久化 Token，完整保留用户本地学习数据。
  Future<void> logout() async {
    await _tryRemoveToken();
  }
}
