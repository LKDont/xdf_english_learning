import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// 本地密码加盐哈希与安全校验工具。
abstract final class PasswordHasher {
  static final Random _secureRandom = Random.secure();

  /// 生成指定字节长度的密码随机盐（默认 16 字节，返回 32 位小写十六进制字符串）。
  static String generateSalt({int byteLength = 16}) {
    final bytes = List<int>.generate(
      byteLength,
      (_) => _secureRandom.nextInt(256),
    );
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// 计算 `SHA-256(password + salt)` 的小写十六进制摘要。
  static String hashPassword(String password, String salt) {
    final bytes = utf8.encode('$password$salt');
    return sha256.convert(bytes).toString();
  }

  /// 使用常量时间比对校验明文密码与已存盐值和摘要是否匹配。
  static bool verifyPassword({
    required String password,
    required String salt,
    required String expectedHash,
  }) {
    final actualHash = hashPassword(password, salt);
    if (actualHash.length != expectedHash.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < actualHash.length; i++) {
      diff |= actualHash.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
    }
    return diff == 0;
  }
}
