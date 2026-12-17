import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:encrypt/encrypt.dart' as enc;

/// 备份文件客户端加密异常。
class BackupCryptoException implements Exception {
  final String message;

  const BackupCryptoException(this.message);

  @override
  String toString() => message;
}

/// 备份导出/WebDAV 上传使用的 AES-256-GCM 加密信封。
///
/// 密码通过 PBKDF2-HMAC-SHA256 派生密钥；密文与 GCM 认证标签一起存入
/// `data` 字段。明文备份仍保持旧 JSON 格式，导入时按格式标记自动识别。
class BackupCipher {
  BackupCipher._();

  static const String magic = 'ptmate-backup-encrypted';
  static const int formatVersion = 1;
  static const int defaultIterations = 100000;
  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _maxIterations = 5000000;

  static final Random _secureRandom = Random.secure();

  static Uint8List _randomBytes(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _secureRandom.nextInt(256);
    }
    return bytes;
  }

  /// 是否为加密信封（旧版本明文备份返回 false）。
  static bool isEnvelope(String content) {
    try {
      var text = content;
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      final decoded = jsonDecode(text);
      return decoded is Map &&
          decoded['format'] == magic &&
          decoded['formatVersion'] == formatVersion;
    } catch (_) {
      return false;
    }
  }

  /// PBKDF2-HMAC-SHA256 密钥派生。
  static Uint8List deriveKey(
    String password,
    List<int> salt,
    int iterations, {
    int keyLength = 32,
  }) {
    final hmac = crypto.Hmac(crypto.sha256, utf8.encode(password));
    final blocks = (keyLength / 32).ceil();
    final output = BytesBuilder(copy: false);
    for (var blockIndex = 1; blockIndex <= blocks; blockIndex++) {
      final blockBytes = [
        ...salt,
        (blockIndex >> 24) & 0xff,
        (blockIndex >> 16) & 0xff,
        (blockIndex >> 8) & 0xff,
        blockIndex & 0xff,
      ];
      var u = hmac.convert(blockBytes).bytes;
      final t = Uint8List.fromList(u);
      for (var round = 1; round < iterations; round++) {
        u = hmac.convert(u).bytes;
        for (var i = 0; i < t.length; i++) {
          t[i] ^= u[i];
        }
      }
      output.add(t);
    }
    return Uint8List.fromList(output.toBytes().sublist(0, keyLength));
  }

  /// 加密 UTF-8 明文，返回带格式标记的 JSON 信封字符串。
  static String encrypt(
    String plaintext,
    String password, {
    int iterations = defaultIterations,
  }) {
    if (password.isEmpty) {
      throw const BackupCryptoException('备份密码不能为空');
    }
    if (iterations <= 0 || iterations > _maxIterations) {
      throw const BackupCryptoException('无效的加密迭代次数');
    }
    final salt = _randomBytes(_saltLength);
    final iv = _randomBytes(_nonceLength);
    final keyBytes = deriveKey(password, salt, iterations);
    final encrypter = enc.Encrypter(
      enc.AES(enc.Key(keyBytes), mode: enc.AESMode.gcm),
    );
    final encrypted = encrypter.encrypt(
      plaintext,
      iv: enc.IV(iv),
    );
    return jsonEncode({
      'format': magic,
      'formatVersion': formatVersion,
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': iterations,
      'cipher': 'aes-256-gcm',
      'salt': base64Encode(salt),
      'iv': base64Encode(iv),
      'data': base64Encode(encrypted.bytes),
    });
  }

  /// 解密信封；密码错误或密文被篡改时抛出 [BackupCryptoException]。
  static String decryptEnvelope(String content, String password) {
    if (password.isEmpty) {
      throw const BackupCryptoException('备份密码不能为空');
    }
    final Map<String, dynamic> envelope;
    try {
      var text = content;
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      envelope = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      throw const BackupCryptoException('加密备份格式无效');
    }
    if (envelope['format'] != magic ||
        envelope['formatVersion'] != formatVersion) {
      throw const BackupCryptoException('不支持的加密备份格式');
    }
    final iterations = envelope['iterations'];
    if (iterations is! int ||
        iterations <= 0 ||
        iterations > _maxIterations) {
      throw const BackupCryptoException('加密备份参数无效');
    }
    try {
      final salt = base64Decode(envelope['salt'] as String);
      final iv = base64Decode(envelope['iv'] as String);
      final data = base64Decode(envelope['data'] as String);
      if (salt.length < 8 || iv.length != _nonceLength || data.isEmpty) {
        throw const BackupCryptoException('加密备份数据不完整');
      }
      final keyBytes = deriveKey(password, salt, iterations);
      final encrypter = enc.Encrypter(
        enc.AES(enc.Key(keyBytes), mode: enc.AESMode.gcm),
      );
      return encrypter.decrypt(
        enc.Encrypted(data),
        iv: enc.IV(iv),
      );
    } on BackupCryptoException {
      rethrow;
    } catch (_) {
      // GCM 标签校验失败、base64 损坏或填充错误统一提示。
      throw const BackupCryptoException('备份密码错误或文件已损坏');
    }
  }
}
