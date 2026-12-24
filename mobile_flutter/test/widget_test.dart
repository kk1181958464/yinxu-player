import 'package:flutter_test/flutter_test.dart';
import 'package:yinxu_mobile/models/lyric_line.dart';
import 'package:yinxu_mobile/services/kugou_crypto.dart';
import 'package:yinxu_mobile/services/updater_service.dart';
import 'package:yinxu_mobile/utils/format.dart';

void main() {
  test('parseLyric parses timestamps and offset', () {
    final lines = parseLyric('[00:10.50]Hello\n[00:05.00]Intro');
    expect(lines.length, 2);
    expect(lines.first.text, 'Intro');
    expect(lines.first.time, 5.0);
    expect(lines.last.text, 'Hello');
    expect(lines.last.time, 10.5);
  });

  test('compareVersions handles semver properly', () {
    expect(UpdaterService.compareVersions('2.0.0', '1.30'), greaterThan(0));
    expect(UpdaterService.compareVersions('v2.0.1', '2.0.0'), greaterThan(0));
    expect(UpdaterService.compareVersions('2.0.0', '2.0.0'), 0);
  });

  test('formatClock formats seconds cleanly', () {
    expect(formatClock(0), '0:00');
    expect(formatClock(65), '1:05');
  });

  // 与 server/util/crypto.js + helper.js + util.js Node 参考向量逐位比对
  test('KugouCrypto matches KuGouMusicApi Node reference vectors bit-for-bit', () {
    expect(KugouCrypto.md5Hex('hello'), '5d41402abc4b2a76b9719d911017c592');
    expect(
      KugouCrypto.calculateMid('0123456789abcdef0123456789abcdef'),
      '176905054734845483393488264506404844848',
    );
    expect(
      KugouCrypto.signatureAndroidParams(
        {'b': '2', 'a': '1', 'clienttime': 1700000000},
        '{"x":1}',
      ),
      'fdef2065c7872291794dea165f3bf557',
    );
    expect(
      KugouCrypto.signKey('abcdef', '123456', 999, 3116),
      '678be7d9d0be1ee94f8e134000a187f6',
    );
    expect(
      KugouCrypto.signParamsKey(1700000000),
      'bad0ee207bf429bd91402b77fc8f7a5b',
    );
    expect(
      KugouCrypto.aesEncrypt(
        'test|123',
        key: KugouCrypto.liteT2Key,
        iv: KugouCrypto.liteT2Iv,
      ).str,
      '700c68f209d3cfd3a4537f0a2e3ea84d',
    );
    expect(
      KugouCrypto.aesEncrypt(
        {'mobile': '13800138000', 'code': '1234'},
        key: '1234567890abcdef',
      ).str,
      'f0830b3de1c0befab54c41e69d528b40d473c1edc49d505d859bf8f8fe0b5aac258627b1240d38d05117e330194bbeab',
    );
    expect(
      KugouCrypto.aesDecrypt(
        'f0830b3de1c0befab54c41e69d528b40d473c1edc49d505d859bf8f8fe0b5aac258627b1240d38d05117e330194bbeab',
        '1234567890abcdef',
      ),
      {'mobile': '13800138000', 'code': '1234'},
    );
    expect(
      KugouCrypto.rsaEncryptRaw({'clienttime': 1700000000, 'token': 'tok123'}),
      '62fa1db8927d61e1879c0ba485de7af1704998f3bfd66acd09e730d27c4582f7'
      '24fdcbceafd64846b34ebd1e6739433a43ac85dd883797387f03a0cad187a567'
      '6abb6d358f627044c5f018832d4c584a6e64222b6b04df0cbb8508e28c0f4cff'
      '52bc1825c0b53833f67a144cc3c68474e793a5329b9f69604ef6eaa9dc6e2b83',
    );
    final plEnc = KugouCrypto.playlistAesEncrypt({'a': 1}, fixedKey: 'av5gf5');
    expect(plEnc.str, 'm8PIKxB0KDb5pwk5zAkFwQ==');
    expect(KugouCrypto.playlistAesDecrypt(plEnc.str, 'av5gf5'), {'a': 1});

    final pkcs1 = KugouCrypto.rsaEncryptPkcs1({'aes': 'av5gf5', 'uid': 0, 'token': ''});
    expect(pkcs1.length, 256);
  });
}
