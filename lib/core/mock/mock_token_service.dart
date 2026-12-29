import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

/// 类 JWT Mock Token 验签状态。
enum MockTokenStatus { valid, malformed, invalidSignature, expired }

/// 解码后的类 JWT Token 载荷声明。
class MockTokenClaims {
  const MockTokenClaims({
    required this.sub,
    required this.email,
    required this.iat,
    required this.exp,
    required this.jti,
  });

  /// 用户唯一标识（对应 `users.id`）。
  final String sub;

  /// 用户邮箱。
  final String email;

  /// 签发时间（Unix 秒）。
  final int iat;

  /// 过期时间（Unix 秒）。
  final int exp;

  /// Token 唯一 ID（UUID v4）。
  final String jti;
}

/// Token 验签结果。
class MockTokenVerificationResult {
  const MockTokenVerificationResult({required this.status, this.claims});

  final MockTokenStatus status;
  final MockTokenClaims? claims;

  bool get isValid => status == MockTokenStatus.valid && claims != null;
}

/// 类 JWT Mock Token 签发与 HMAC-SHA256 验签服务。
///
/// 格式：`base64UrlNoPad(header).base64UrlNoPad(payload).base64UrlNoPad(hmacSha256)`
class MockTokenService {
  MockTokenService({
    String secret = _defaultSecret,
    this.defaultTtl = const Duration(days: 7),
    Uuid? uuid,
  }) : _secretBytes = utf8.encode(secret),
       _uuid = uuid ?? const Uuid();

  static const String _defaultSecret = 'readflow-local-hs256-signing-key-v1';

  final List<int> _secretBytes;
  final Duration defaultTtl;
  final Uuid _uuid;

  /// 签发 HS256 类 JWT Token，默认有效期 7 天。
  String issueToken({
    required String userId,
    required String email,
    DateTime? now,
    Duration? ttl,
  }) {
    final issuedAt = (now ?? DateTime.now()).toUtc();
    final expiresAt = issuedAt.add(ttl ?? defaultTtl);

    final headerJson = jsonEncode(const <String, String>{
      'alg': 'HS256',
      'typ': 'JWT',
    });
    final payloadJson = jsonEncode(<String, Object>{
      'sub': userId,
      'email': email,
      'iat': issuedAt.millisecondsSinceEpoch ~/ 1000,
      'exp': expiresAt.millisecondsSinceEpoch ~/ 1000,
      'jti': _uuid.v4(),
    });

    final encodedHeader = _base64UrlEncodeNoPad(utf8.encode(headerJson));
    final encodedPayload = _base64UrlEncodeNoPad(utf8.encode(payloadJson));
    final signingInput = '$encodedHeader.$encodedPayload';
    final signature = _sign(signingInput);

    return '$signingInput.$signature';
  }

  /// 校验 Token 格式、HMAC-SHA256 签名及有效期。
  MockTokenVerificationResult verifyToken(String token, {DateTime? now}) {
    final normalized = extractRawToken(token);
    if (normalized.isEmpty) {
      return const MockTokenVerificationResult(
        status: MockTokenStatus.malformed,
      );
    }

    final parts = normalized.split('.');
    if (parts.length != 3 || parts.any((part) => part.isEmpty)) {
      return const MockTokenVerificationResult(
        status: MockTokenStatus.malformed,
      );
    }

    final encodedHeader = parts[0];
    final encodedPayload = parts[1];
    final providedSignature = parts[2];

    final Map<String, dynamic> headerMap;
    final Map<String, dynamic> payloadMap;
    try {
      final headerDecoded = utf8.decode(_base64UrlDecodeNoPad(encodedHeader));
      final payloadDecoded = utf8.decode(_base64UrlDecodeNoPad(encodedPayload));
      final h = jsonDecode(headerDecoded);
      final p = jsonDecode(payloadDecoded);
      if (h is! Map<String, dynamic> || p is! Map<String, dynamic>) {
        return const MockTokenVerificationResult(
          status: MockTokenStatus.malformed,
        );
      }
      headerMap = h;
      payloadMap = p;
    } on Object {
      return const MockTokenVerificationResult(
        status: MockTokenStatus.malformed,
      );
    }

    if (headerMap['alg'] != 'HS256' || headerMap['typ'] != 'JWT') {
      return const MockTokenVerificationResult(
        status: MockTokenStatus.malformed,
      );
    }

    final expectedSignature = _sign('$encodedHeader.$encodedPayload');
    if (!_constantTimeEquals(providedSignature, expectedSignature)) {
      return const MockTokenVerificationResult(
        status: MockTokenStatus.invalidSignature,
      );
    }

    final sub = payloadMap['sub'];
    final email = payloadMap['email'];
    final iat = payloadMap['iat'];
    final exp = payloadMap['exp'];
    final jti = payloadMap['jti'];
    if (sub is! String ||
        sub.isEmpty ||
        email is! String ||
        email.isEmpty ||
        iat is! int ||
        exp is! int ||
        jti is! String ||
        jti.isEmpty) {
      return const MockTokenVerificationResult(
        status: MockTokenStatus.malformed,
      );
    }

    final claims = MockTokenClaims(
      sub: sub,
      email: email,
      iat: iat,
      exp: exp,
      jti: jti,
    );

    final nowSeconds =
        (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch ~/ 1000;
    if (nowSeconds >= exp) {
      return MockTokenVerificationResult(
        status: MockTokenStatus.expired,
        claims: claims,
      );
    }

    return MockTokenVerificationResult(
      status: MockTokenStatus.valid,
      claims: claims,
    );
  }

  /// 生成标准 `Authorization: Bearer <token>` 请求头值。
  static String formatBearerHeader(String token) => 'Bearer $token';

  /// 兼容裸 Token 或 `Bearer <token>` 格式提取纯 Token 字符串。
  static String extractRawToken(String rawOrBearer) {
    final trimmed = rawOrBearer.trim();
    const bearerPrefix = 'Bearer ';
    if (trimmed.startsWith(bearerPrefix)) {
      return trimmed.substring(bearerPrefix.length).trim();
    }
    return trimmed;
  }

  String _sign(String signingInput) {
    final hmac = Hmac(sha256, _secretBytes);
    final digest = hmac.convert(utf8.encode(signingInput));
    return _base64UrlEncodeNoPad(digest.bytes);
  }

  static String _base64UrlEncodeNoPad(List<int> bytes) {
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static List<int> _base64UrlDecodeNoPad(String input) {
    final normalized = base64Url.normalize(input);
    return base64Url.decode(normalized);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

final Provider<MockTokenService> mockTokenServiceProvider =
    Provider<MockTokenService>((Ref ref) => MockTokenService());
