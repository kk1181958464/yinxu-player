import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// 酷狗概念版（Lite）本地加签与加密算法（1:1 移植自 server/util/crypto.js + helper.js + util.js）
class KugouCrypto {
  static const int liteAppid = 3116;
  static const int liteClientver = 11440;
  static const String liteAndroidSalt = 'LnT6xpN3khm36zse0QzvmgTZ3waWdRSA';
  static const String liteSignKeySalt = '185672dd44712f60bb1736df5a377e82';

  static const String liteT2Key = 'fd14b35e3f81af3817a20ae7adae7020';
  static const String liteT2Iv = '17a20ae7adae7020';
  static const String liteT1Key = '5e4ef500e9597fe004bd09a46d8add98';
  static const String liteT1Iv = '04bd09a46d8add98';
  static const String liteTokenKey = 'c24f74ca2820225badc01946dba4fdf7';
  static const String liteTokenIv = 'adc01946dba4fdf7';

  static final BigInt _liteRsaN = BigInt.parse(
    'c40a2d0da76511f3bb1cc2bbd3afbd8bea83b4d6b05b6c13eb8920c53f1af767'
    '9b32ba0d0edb843240ef1b836efed3ee240734c14c1399fd6594d16af22f5252'
    '5d14d72e0155c6dcc8638d4f7bb94f3a0b1f4c29f991972f2a160a25eb0a9e72'
    '4336be7f69bbd319ffab1c6dd8470b021dc434f3faba89f4a2a01b33bdbdd08b',
    radix: 16,
  );
  static final BigInt _liteRsaE = BigInt.from(0x10001);
  static const int _rsaKeyBytes = 128; // 1024-bit

  static final Random _secureRng = Random.secure();

  static String md5Hex(String input) {
    return md5.convert(utf8.encode(input)).toString();
  }

  static String randomString(int len) {
    const chars = '1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final buf = StringBuffer();
    for (var i = 0; i < len; i++) {
      buf.write(chars[_secureRng.nextInt(chars.length)]);
    }
    return buf.toString();
  }

  static String getGuid() {
    String s4() => _secureRng.nextInt(0x10000).toRadixString(16).padLeft(4, '0');
    return '${s4()}${s4()}-${s4()}-${s4()}-${s4()}-${s4()}${s4()}${s4()}';
  }

  static String calculateMid(String str) {
    final digest = md5Hex(str);
    return BigInt.parse(digest, radix: 16).toString();
  }

  static String generateWebGLHash() {
    final hi = BigInt.from(_secureRng.nextInt(0x7fffffff));
    final lo = BigInt.from(_secureRng.nextInt(0x7fffffff));
    return ((hi << 32) | lo).toString();
  }

  static Uint8List _normalizeBytes(dynamic data) {
    if (data is Uint8List) return data;
    final str = data is String ? data : jsonEncode(data);
    return Uint8List.fromList(utf8.encode(str));
  }

  static String _bytesToHex(Uint8List bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  static Uint8List _hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'\s+'), '');
    final len = clean.length ~/ 2;
    final out = Uint8List(len);
    for (var i = 0; i < len; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static Uint8List _aesCbcEncryptBytes(Uint8List plain, Uint8List key, Uint8List iv) {
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      CBCBlockCipher(AESEngine()),
    )..init(
        true,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
          ParametersWithIV<KeyParameter>(KeyParameter(key), iv),
          null,
        ),
      );
    return cipher.process(plain);
  }

  static Uint8List _aesCbcDecryptBytes(Uint8List cipherText, Uint8List key, Uint8List iv) {
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      CBCBlockCipher(AESEngine()),
    )..init(
        false,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
          ParametersWithIV<KeyParameter>(KeyParameter(key), iv),
          null,
        ),
      );
    return cipher.process(cipherText);
  }

  /// AES-CBC-PKCS7 加密，与 server/util/crypto.js `cryptoAesEncrypt` 完全一致
  static ({String str, String key}) aesEncrypt(
    dynamic data, {
    String? key,
    String? iv,
  }) {
    final plain = _normalizeBytes(data);
    String useKey;
    String useIv;
    var tempKey = '';

    if (key != null && key.isNotEmpty && iv != null && iv.isNotEmpty) {
      useKey = key;
      useIv = iv;
    } else {
      tempKey = (key != null && key.isNotEmpty) ? key : randomString(16).toLowerCase();
      useKey = md5Hex(tempKey).substring(0, 32);
      useIv = useKey.substring(useKey.length - 16);
    }

    final encrypted = _aesCbcEncryptBytes(
      plain,
      Uint8List.fromList(utf8.encode(useKey)),
      Uint8List.fromList(utf8.encode(useIv)),
    );
    return (str: _bytesToHex(encrypted), key: tempKey);
  }

  /// AES-CBC-PKCS7 解密，与 `cryptoAesDecrypt` 完全一致
  static dynamic aesDecrypt(String hexData, String key, [String? iv]) {
    var useKey = key;
    String useIv;
    if (iv == null || iv.isEmpty) {
      useKey = md5Hex(key).substring(0, 32);
      useIv = useKey.substring(useKey.length - 16);
    } else {
      useIv = iv;
    }

    final decrypted = _aesCbcDecryptBytes(
      _hexToBytes(hexData),
      Uint8List.fromList(utf8.encode(useKey)),
      Uint8List.fromList(utf8.encode(useIv)),
    );
    final text = utf8.decode(decrypted, allowMalformed: true);
    try {
      return jsonDecode(text);
    } catch (_) {
      return text;
    }
  }

  /// 注册设备/歌单专用 AES-128-CBC (Base64)，与 `playlistAesEncrypt` 一致
  static ({String key, String str}) playlistAesEncrypt(dynamic data, {String? fixedKey}) {
    final plain = _normalizeBytes(data);
    final key = fixedKey ?? randomString(6).toLowerCase();
    final hash = md5Hex(key);
    final encKey = Uint8List.fromList(utf8.encode(hash.substring(0, 16)));
    final iv = Uint8List.fromList(utf8.encode(hash.substring(16, 32)));
    final encrypted = _aesCbcEncryptBytes(plain, encKey, iv);
    return (key: key, str: base64Encode(encrypted));
  }

  /// 注册设备/歌单专用 AES-128-CBC (Base64) 解密，与 `playlistAesDecrypt` 一致
  static dynamic playlistAesDecrypt(String base64Str, String key) {
    final hash = md5Hex(key);
    final encKey = Uint8List.fromList(utf8.encode(hash.substring(0, 16)));
    final iv = Uint8List.fromList(utf8.encode(hash.substring(16, 32)));
    final decrypted = _aesCbcDecryptBytes(base64Decode(base64Str), encKey, iv);
    final text = utf8.decode(decrypted, allowMalformed: true);
    try {
      return jsonDecode(text);
    } catch (_) {
      return text;
    }
  }

  static String _rsaModPow(Uint8List block) {
    final msg = BigInt.parse(_bytesToHex(block), radix: 16);
    final enc = msg.modPow(_liteRsaE, _liteRsaN);
    return enc.toRadixString(16).padLeft(_rsaKeyBytes * 2, '0');
  }

  /// RSA 原始无填充（右侧补 0 到 128 字节），与 `cryptoRSAEncrypt` 一致
  static String rsaEncryptRaw(dynamic data) {
    final bytes = _normalizeBytes(data);
    if (bytes.length > _rsaKeyBytes) {
      throw ArgumentError('RSA data length exceeds key size');
    }
    final padded = Uint8List(_rsaKeyBytes);
    padded.setRange(0, bytes.length, bytes);
    return _rsaModPow(padded);
  }

  /// RSAES-PKCS1-V1_5 加密，与 `rsaEncrypt2` 一致
  static String rsaEncryptPkcs1(dynamic data) {
    final bytes = _normalizeBytes(data);
    final psLen = _rsaKeyBytes - 3 - bytes.length;
    if (psLen < 8) {
      throw ArgumentError('RSA PKCS1 data length exceeds key size');
    }
    final block = Uint8List(_rsaKeyBytes);
    block[0] = 0x00;
    block[1] = 0x02;
    for (var i = 0; i < psLen; i++) {
      block[2 + i] = _secureRng.nextInt(255) + 1; // 非零随机字节
    }
    block[2 + psLen] = 0x00;
    block.setRange(3 + psLen, _rsaKeyBytes, bytes);
    return _rsaModPow(block);
  }

  /// Android 概念版请求签名，与 `signatureAndroidParams` 一致
  static String signatureAndroidParams(Map<String, dynamic> params, [String data = '']) {
    final keys = params.keys.toList()..sort();
    final sb = StringBuffer();
    for (final k in keys) {
      final v = params[k];
      final valStr = (v is Map || v is List) ? jsonEncode(v) : '$v';
      sb.write('$k=$valStr');
    }
    return md5Hex('$liteAndroidSalt${sb.toString()}$data$liteAndroidSalt');
  }

  /// 音视频取链 key，与 `signKey` 一致
  static String signKey(
    String hash,
    String mid,
    dynamic userid, [
    int appid = liteAppid,
  ]) {
    final uid = (userid == null || '$userid'.isEmpty) ? 0 : userid;
    return md5Hex('$hash$liteSignKeySalt$appid$mid$uid');
  }

  /// 参数密钥签名，与 `signParamsKey` 一致
  static String signParamsKey(
    dynamic data, {
    int appid = liteAppid,
    int clientver = liteClientver,
  }) {
    return md5Hex('$appid$liteAndroidSalt$clientver$data');
  }

  /// KRC 歌词解码（跳过前 4 字节，16 字节 XOR + zlib 解压）
  static String decodeKrcLyrics(String base64Krc) {
    try {
      final raw = base64Decode(base64Krc.replaceAll(RegExp(r'\s+'), ''));
      if (raw.length <= 4) return '';
      const enKey = [
        64, 71, 97, 119, 94, 50, 116, 71,
        81, 54, 49, 45, 206, 210, 110, 105,
      ];
      final body = Uint8List(raw.length - 4);
      for (var i = 0; i < body.length; i++) {
        body[i] = raw[i + 4] ^ enKey[i % enKey.length];
      }
      final inflated = ZLibCodec().decode(body);
      return utf8.decode(inflated, allowMalformed: true);
    } catch (_) {
      return '';
    }
  }
}
