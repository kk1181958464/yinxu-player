import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../models/user_profile.dart';
import 'kugou_crypto.dart';

class SongUnavailableError implements Exception {
  final String message;
  const SongUnavailableError([this.message = '这首歌已下架，暂时无法播放']);
  @override
  String toString() => message;
}

class SongsPageResult {
  final List<SongItem> songs;
  final int page;
  final int pagesize;
  final int total;

  const SongsPageResult({
    required this.songs,
    required this.page,
    required this.pagesize,
    required this.total,
  });
}

/// 纯直连酷狗官方接口客户端（概念版 Lite 协议，不经过任何第三方中转服务器）
class KugouApi {
  static const String _gatewayBase = 'https://gateway.kugou.com';
  static const String _cookieKey = 'kugou_api_cookie';

  final SharedPreferences _prefs;
  late final Dio _dio;
  final Map<String, String> _cookies = {};

  KugouApi(this._prefs) {
    _loadCookies();
    _ensureDeviceIdentity();

    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 40),
        sendTimeout: const Duration(seconds: 20),
        validateStatus: (code) => code != null && code >= 200 && code < 500,
      ),
    );
  }

  // ---------- 本地 Cookie & 设备指纹管理 ----------

  void _loadCookies() {
    final raw = _prefs.getString(_cookieKey) ?? '';
    for (final part in raw.split(';')) {
      final trimmed = part.trim();
      final idx = trimmed.indexOf('=');
      if (idx > 0) {
        _cookies[trimmed.substring(0, idx).trim()] = trimmed.substring(idx + 1).trim();
      }
    }
  }

  void _saveCookies() {
    final serialized = _cookies.entries
        .where((e) => e.key.isNotEmpty)
        .map((e) => '${e.key}=${e.value}')
        .join(';');
    _prefs.setString(_cookieKey, serialized);
  }

  void _ensureDeviceIdentity() {
    var dirty = false;
    void ensure(String key, String Function() gen) {
      if (_cookies[key] == null || _cookies[key]!.isEmpty) {
        _cookies[key] = gen();
        dirty = true;
      }
    }

    ensure('KUGOU_API_PLATFORM', () => 'lite');
    ensure('KUGOU_API_GUID', () => KugouCrypto.md5Hex(KugouCrypto.getGuid()));
    ensure('KUGOU_API_MID', () => KugouCrypto.calculateMid(_cookies['KUGOU_API_GUID']!));
    ensure('KUGOU_API_DEV', () => KugouCrypto.randomString(10).toUpperCase());
    ensure('KUGOU_API_MAC', () => '02:00:00:00:00:00');
    ensure('KUGOU_API_WEBGL', () => KugouCrypto.generateWebGLHash());

    if (dirty) _saveCookies();
  }

  String readCookie() => _cookies.entries.map((e) => '${e.key}=${e.value}').join(';');

  String _cookie(String key, [String fallback = '']) => _cookies[key] ?? fallback;

  void setCookiePair(String key, String value) {
    final k = key.trim();
    if (k.isEmpty) return;
    final stable = k.startsWith('KUGOU_API_') && k != 'KUGOU_API_PLATFORM';
    final prev = _cookies[k];
    if (stable && prev != null && prev.isNotEmpty && value.isNotEmpty) return;
    _cookies[k] = value.trim();
    _saveCookies();
  }

  bool get hasLoginToken =>
      (_cookies['token']?.isNotEmpty ?? false) &&
      (_cookies['userid']?.isNotEmpty ?? false) &&
      _cookies['userid'] != '0';

  String getStoredUserid() {
    final raw = _cookies['userid'] ?? '';
    if (raw.isEmpty || raw == '0') return '';
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }

  void clearAuthCookies() {
    for (final k in const [
      'token',
      'userid',
      't1',
      't2',
      'vip_token',
      'vip_type',
      'KuGou_Token',
      'KugooID',
    ]) {
      _cookies.remove(k);
    }
    _saveCookies();
  }

  // ---------- 通用直连签名传输层（1:1 对应 server/util/request.js） ----------

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return data.map((k, v) => MapEntry(k.toString(), v));
    if (data is String && data.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return decoded.map((k, v) => MapEntry(k.toString(), v));
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  String _apiFailMessage(dynamic data, String fallback) {
    final d = _asMap(data);
    if (d.isEmpty) return fallback;
    final code = d['error_code'] ?? d['errcode'];
    final msg = d['error'] ?? d['error_msg'] ?? d['errmsg'] ?? d['msg'] ?? d['message'];
    if (msg != null && msg.toString().trim().isNotEmpty) {
      final s = msg.toString().trim();
      if (s == '本次请求需要验证') return '平台要求安全验证，请稍后重试或重新登录';
      return s;
    }
    if (int.tryParse(code?.toString() ?? '') == 20028) {
      return '平台要求安全验证，请稍后重试';
    }
    if (code != null) return '$fallback（error_code $code）';
    return fallback;
  }

  String _dioErrorMessage(DioException e, String fallback) {
    final respData = e.response?.data;
    if (respData != null) {
      final parsed = _apiFailMessage(respData, '');
      if (parsed.isNotEmpty) return parsed;
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      return '请求超时，请稍后重试';
    }
    if (e.type == DioExceptionType.connectionError) return '无法连接酷狗音乐服务';
    return fallback;
  }

  Future<Response<dynamic>> _directRequest({
    required String url,
    String baseUrl = _gatewayBase,
    String method = 'GET',
    Map<String, dynamic>? params,
    dynamic data,
    Map<String, dynamic>? headers,
    bool encryptKey = false,
    bool clearDefaultParams = false,
    bool notSignature = false,
    String? overrideDfid,
    ResponseType responseType = ResponseType.plain,
  }) async {
    _ensureDeviceIdentity();

    final dfid = (overrideDfid != null && overrideDfid.isNotEmpty)
        ? overrideDfid
        : (_cookie('dfid').isNotEmpty ? _cookie('dfid') : '-');
    final mid = _cookie('KUGOU_API_MID');
    const uuid = '-';
    final token = _cookie('token');
    final userid = _cookie('userid');
    final clienttime = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    final queryParams = <String, dynamic>{};
    if (!clearDefaultParams) {
      queryParams['dfid'] = dfid;
      queryParams['mid'] = mid;
      queryParams['uuid'] = uuid;
      queryParams['appid'] = KugouCrypto.liteAppid;
      queryParams['clientver'] = KugouCrypto.liteClientver;
      queryParams['clienttime'] = clienttime;
      if (token.isNotEmpty) queryParams['token'] = token;
      if (userid.isNotEmpty && userid != '0') queryParams['userid'] = userid;
    }
    if (params != null) {
      queryParams.addAll(params);
    }

    if (encryptKey) {
      queryParams['key'] = KugouCrypto.signKey(
        (queryParams['hash'] ?? '').toString(),
        (queryParams['mid'] ?? mid).toString(),
        queryParams['userid'] ?? (userid.isEmpty ? 0 : userid),
        int.tryParse('${queryParams['appid'] ?? KugouCrypto.liteAppid}') ?? KugouCrypto.liteAppid,
      );
    }

    // 统一序列化 body，确保签名串与发送字节完全一致
    String signBody = '';
    dynamic sendData;
    String? contentType;
    if (data is Map || data is List) {
      signBody = jsonEncode(data);
      sendData = signBody;
      contentType = 'application/json; charset=utf-8';
    } else if (data is String) {
      signBody = data;
      sendData = data;
      contentType = 'text/plain; charset=utf-8';
    }

    if (!queryParams.containsKey('signature') && !notSignature) {
      queryParams['signature'] = KugouCrypto.signatureAndroidParams(queryParams, signBody);
    }

    final reqHeaders = <String, dynamic>{
      'User-Agent': 'Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi',
      'Content-Type': ?contentType,
      ...?headers,
      'dfid': dfid,
      'clienttime': '${queryParams['clienttime'] ?? clienttime}',
      'mid': mid,
      'kg-rc': '1',
      'kg-thash': '5d816a0',
      'kg-rec': '1',
      'kg-rf': 'B9EDA08A64250DEFFBCADDEE00F8F25F',
    };

    final res = await _dio.request<dynamic>(
      '$baseUrl$url',
      data: sendData,
      queryParameters: queryParams,
      options: Options(
        method: method.toUpperCase(),
        headers: reqHeaders,
        responseType: responseType,
      ),
    );

    // 合并酷狗响应 Set-Cookie
    final setCookies = res.headers['set-cookie'];
    if (setCookies != null) {
      for (final line in setCookies) {
        final first = line.split(';').first;
        final i = first.indexOf('=');
        if (i > 0) {
          setCookiePair(first.substring(0, i).trim(), first.substring(i + 1).trim());
        }
      }
    }

    return res;
  }

  List<Map<String, dynamic>> _extractArrayPayload(dynamic data) {
    final root = _asMap(data);
    final rawInner = root['data'];
    final inner = rawInner is Map ? _asMap(rawInner) : root;
    final candidates = <dynamic>[
      if (rawInner is List) rawInner,
      inner['info'],
      inner['list'],
      inner['lists'],
      inner['playlist'],
      inner['playlists'],
      inner['songs'],
      inner['song_list'],
      inner['files'],
      root['info'],
      root['list'],
    ];
    for (final c in candidates) {
      if (c is List) {
        return c.whereType<Map>().map(_asMap).toList();
      }
    }
    return const [];
  }

  // ---------- 1. 设备注册（/risk/v2/r_register_dev） ----------

  Future<void> registerDev() async {
    _ensureDeviceIdentity();
    final guid = _cookie('KUGOU_API_GUID');
    final userid = int.tryParse(_cookie('userid')) ?? 0;
    final token = _cookie('token');

    final dataMap = <String, dynamic>{
      'availableRamSize': 4983533568,
      'availableRomSize': 48114719,
      'availableSDSize': 48114717,
      'basebandVer': '',
      'batteryLevel': 100,
      'batteryStatus': 3,
      'brand': 'Redmi',
      'buildSerial': 'unknown',
      'device': 'marble',
      'imei': guid,
      'imsi': '',
      'manufacturer': 'Xiaomi',
      'uuid': guid,
      'accelerometer': false,
      'accelerometerValue': '',
      'gravity': false,
      'gravityValue': '',
      'gyroscope': false,
      'gyroscopeValue': '',
      'light': false,
      'lightValue': '',
      'magnetic': false,
      'magneticValue': '',
      'orientation': false,
      'orientationValue': '',
      'pressure': false,
      'pressureValue': '',
      'step_counter': false,
      'step_counterValue': '',
      'temperature': false,
      'temperatureValue': '',
    };

    final aesEnc = KugouCrypto.playlistAesEncrypt(dataMap);
    final p = KugouCrypto.rsaEncryptPkcs1({'aes': aesEnc.key, 'uid': userid, 'token': token});

    try {
      final res = await _directRequest(
        baseUrl: 'https://userservice.kugou.com',
        url: '/risk/v2/r_register_dev',
        method: 'POST',
        data: aesEnc.str,
        params: {'part': 1, 'platid': 1, 'p': p},
        responseType: ResponseType.bytes,
      );
      final rawBytes = res.data is Uint8List
          ? res.data as Uint8List
          : Uint8List.fromList((res.data as List).cast<int>());
      final decoded = KugouCrypto.playlistAesDecrypt(base64Encode(rawBytes), aesEnc.key);
      final body = _asMap(decoded);
      final inner = _asMap(body['data']);
      final dfid = (inner['dfid'] ?? body['dfid'] ?? '').toString();
      if (dfid.isNotEmpty) {
        setCookiePair('dfid', dfid);
      }
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '无法连接酷狗音乐服务'));
    }
  }

  // ---------- 2. 首页新歌速递（/musicadservice/container/v1/newsong_publish） ----------

  Future<SongsPageResult> fetchTopSongsPage({int page = 1, int pagesize = 20}) async {
    try {
      final res = await _directRequest(
        url: '/musicadservice/container/v1/newsong_publish',
        method: 'POST',
        data: {
          'rank_id': 21608,
          'userid': int.tryParse(_cookie('userid')) ?? 0,
          'page': page,
          'pagesize': pagesize,
          'tags': const [],
        },
      );
      final body = _asMap(res.data);
      final rawData = body['data'];
      dynamic list;
      if (rawData is List) {
        list = rawData;
      } else if (rawData is Map) {
        list = rawData['song_list'] ?? rawData['list'] ?? const [];
      } else {
        list = const [];
      }
      final songs = (list is List)
          ? list.whereType<Map>().map((e) => SongItem.fromRaw(_asMap(e))).toList()
          : <SongItem>[];
      final total = int.tryParse(body['total']?.toString() ?? '') ?? 0;
      return SongsPageResult(songs: songs, page: page, pagesize: pagesize, total: total);
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '推荐加载失败'));
    }
  }

  // ---------- 3. 搜索歌曲（/v2/search/song @ complexsearch.kugou.com） ----------

  Future<SongsPageResult> searchSongsPage(
    String keywords, {
    int page = 1,
    int pagesize = 30,
  }) async {
    try {
      final res = await _directRequest(
        url: '/v2/search/song',
        method: 'GET',
        params: {
          'keyword': keywords,
          'page': page,
          'pagesize': pagesize,
          'platform': 'AndroidFilter',
          'iscorrection': 1,
          'privilegefilter': 0,
          'area_code': 1,
          'dopicfull': 1,
          'clientver': 201,
        },
        headers: const {'x-router': 'complexsearch.kugou.com'},
      );
      final body = _asMap(res.data);
      final payload = _asMap(body['data']);
      final list = payload['lists'] ?? payload['info'] ?? payload['songs'] ?? body['data'];
      final songs = (list is List)
          ? list.whereType<Map>().map((e) => SongItem.fromRaw(_asMap(e))).toList()
          : <SongItem>[];
      return SongsPageResult(
        songs: songs,
        page: int.tryParse(payload['page']?.toString() ?? '') ?? page,
        pagesize: int.tryParse(payload['pagesize']?.toString() ?? '') ?? pagesize,
        total: int.tryParse(payload['total']?.toString() ?? '') ?? 0,
      );
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '搜索失败'));
    }
  }

  // ---------- 4. 音频取链（/v5/url @ trackercdn.kugou.com） ----------

  String _pickUrl(Map<String, dynamic> payload) {
    final inner = _asMap(payload['data']);
    final candidates = <dynamic>[
      payload['url'],
      payload['play_url'],
      inner['url'],
      inner['play_url'],
      payload['backupUrl'],
      inner['backupUrl'],
    ];
    for (final c in candidates) {
      if (c == null) continue;
      if (c is List && c.isNotEmpty && c.first != null) {
        final s = c.first.toString();
        if (s.startsWith('http')) return s;
      }
      if (c is String && c.startsWith('http')) return c;
    }
    return '';
  }

  Future<String> fetchSongUrl(
    SongItem song, {
    bool freePart = true,
    int quality = 128,
  }) async {
    if (_cookie('dfid').isEmpty) {
      await registerDev();
    }

    Future<String> requestUrl(int q) async {
      final hash = (q == 320 && song.hqHash != null && song.hqHash!.isNotEmpty)
          ? song.hqHash!
          : song.hash;
      final dfid = _cookie('dfid').isNotEmpty ? _cookie('dfid') : KugouCrypto.randomString(24);
      try {
        final res = await _directRequest(
          url: '/v5/url',
          method: 'GET',
          params: {
            'album_id': int.tryParse(song.albumId) ?? 0,
            'area_code': 1,
            'hash': hash.toLowerCase(),
            'ssa_flag': 'is_fromtrack',
            'version': 11430,
            'page_id': 967177915,
            'quality': q,
            'album_audio_id': int.tryParse(song.albumAudioId) ?? 0,
            'behavior': 'play',
            'pid': 411,
            'cmd': 26,
            'pidversion': 3001,
            'IsFreePart': freePart ? 1 : 0,
            'ppage_id': '356753938,823673182,967485191',
            'cdnBackup': 1,
            'module': '',
            'clientver': 11430,
          },
          headers: const {'x-router': 'trackercdn.kugou.com'},
          encryptKey: true,
          overrideDfid: dfid,
        );
        final body = _asMap(res.data);
        if (body['error'] == '本次请求需要验证' ||
            int.tryParse(body['errcode']?.toString() ?? '') == 20028) {
          throw Exception('平台要求安全验证，请稍后再试或重新登录');
        }
        if (int.tryParse(body['status']?.toString() ?? '') == 0 && body['error'] != null) {
          throw Exception(body['error'].toString());
        }
        final url = _pickUrl(body);
        if (url.isEmpty && int.tryParse(body['status']?.toString() ?? '') == 3) {
          throw const SongUnavailableError();
        }
        return url;
      } on DioException catch (e) {
        throw Exception(_dioErrorMessage(e, '获取音频地址失败'));
      }
    }

    if (quality == 320 && (song.hqHash == null || song.hqHash!.isEmpty)) {
      return requestUrl(128);
    }

    try {
      final url = await requestUrl(quality);
      if (url.isNotEmpty) return url;
      if (quality == 320) return await requestUrl(128);
      return '';
    } catch (e) {
      if (quality == 320) return requestUrl(128);
      rethrow;
    }
  }

  /// 直连酷狗 CDN 候选列表（不再走任何第三方音频代理）
  List<String> buildAudioCandidates(String url) {
    final out = <String>[];
    if (url.isEmpty) return out;
    out.add(url);
    try {
      final uri = Uri.parse(url);
      final host = uri.host.toLowerCase();
      final isKugou = host == 'kugou.com' || host.endsWith('.kugou.com');
      if (isKugou && uri.scheme == 'http') {
        final upgraded = uri.replace(scheme: 'https').toString();
        if (!out.contains(upgraded)) out.add(upgraded);
      }
    } catch (_) {}
    return out;
  }

  // ---------- 5. MV 取链（/v2/interface/index @ trackermv.kugou.com） ----------

  Future<String> fetchMvUrl(String hash) async {
    if (hash.isEmpty) throw Exception('这首歌没有 MV');
    try {
      final res = await _directRequest(
        url: '/v2/interface/index',
        method: 'GET',
        params: {
          'backupdomain': 1,
          'cmd': 123,
          'ext': 'mp4',
          'ismp3': 0,
          'hash': hash,
          'pid': 1,
          'type': 1,
        },
        encryptKey: true,
        headers: const {'x-router': 'trackermv.kugou.com'},
      );
      final body = _asMap(res.data);
      if (int.tryParse(body['status']?.toString() ?? '') == 0) {
        throw Exception('这首歌暂时没有可播放的 MV');
      }
      final payload = body['data'];
      Map<String, dynamic> entry = {};
      if (payload is Map) {
        final map = _asMap(payload);
        final candidate = map[hash.toLowerCase()] ?? map[hash];
        if (candidate is Map) entry = _asMap(candidate);
      } else if (payload is List && payload.isNotEmpty && payload.first is Map) {
        entry = _asMap(payload.first);
      }
      var backup = '';
      if (entry['backupdownurl'] is List && (entry['backupdownurl'] as List).isNotEmpty) {
        backup = (entry['backupdownurl'] as List).first.toString();
      }
      final url = (entry['downurl']?.toString() ?? '').isNotEmpty
          ? entry['downurl'].toString()
          : backup;
      if (url.isEmpty) throw Exception('这首歌暂时没有可播放的 MV');
      return url;
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, 'MV 加载失败'));
    }
  }

  // ---------- 6. 歌单补封面（/v2/get_res_privilege/lite @ media.store.kugou.com） ----------

  Future<void> fillMissingCovers(List<SongItem> songs) async {
    final missing = songs.where((s) => s.hash.isNotEmpty && s.cover.isEmpty).toList();
    for (var i = 0; i < missing.length; i += 50) {
      final chunk = missing.sublist(i, (i + 50).clamp(0, missing.length));
      try {
        final resource = chunk
            .map((s) => {
                  'type': 'audio',
                  'page_id': 0,
                  'hash': s.hash.toLowerCase(),
                  'album_id': int.tryParse(s.albumId) ?? 0,
                })
            .toList();
        final res = await _directRequest(
          url: '/v2/get_res_privilege/lite',
          method: 'POST',
          data: {
            'appid': KugouCrypto.liteAppid,
            'area_code': 1,
            'behavior': 'play',
            'clientver': KugouCrypto.liteClientver,
            'need_hash_offset': 1,
            'relate': 1,
            'support_verify': 1,
            'resource': resource,
            'qualities': const [
              '128',
              '320',
              'flac',
              'high',
              'viper_atmos',
              'viper_tape',
              'viper_clear',
              'super',
              'multitrack',
            ],
          },
          headers: const {'x-router': 'media.store.kugou.com'},
        );
        final body = _asMap(res.data);
        final dataList = body['data'];
        if (dataList is! List) continue;
        final images = <String, String>{};
        for (final item in dataList.whereType<Map>()) {
          final h = (item['hash'] ?? '').toString().toUpperCase();
          final info = item['info'];
          final img = info is Map ? (info['image'] ?? '').toString() : '';
          if (h.isNotEmpty && img.isNotEmpty) images[h] = img;
        }
        for (final s in chunk) {
          final img = images[s.hash.toUpperCase()];
          if (img != null && img.isNotEmpty) {
            s.albumCover = secureImageUrl(img.replaceAll('{size}', '240'));
          }
        }
      } catch (_) {}
    }
  }

  // ---------- 7. 歌词搜索与下载（lyrics.kugou.com） ----------

  String _decodeBase64Utf8(String value) {
    final text = value.trim();
    if (text.isEmpty) return '';
    if (RegExp(r'\[\d{1,3}:\d{1,2}').hasMatch(text)) return text;
    try {
      final bytes = base64Decode(text.replaceAll(RegExp(r'\s+'), ''));
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  Future<String> fetchLyricText(SongItem song) async {
    List<Map<String, dynamic>> readCandidates(Map<String, dynamic> payload) {
      final direct = payload['candidates'];
      if (direct is List) return direct.whereType<Map>().map(_asMap).toList();
      final inner = _asMap(payload['data'])['candidates'];
      if (inner is List) return inner.whereType<Map>().map(_asMap).toList();
      return const [];
    }

    bool hasValid(List<Map<String, dynamic>> list) => list.any(
          (e) =>
              (e['id']?.toString().isNotEmpty ?? false) &&
              (e['accesskey']?.toString().isNotEmpty ?? false),
        );

    final durationMs = song.durationSeconds > 0 ? song.durationSeconds * 1000 : 0;
    var candidates = <Map<String, dynamic>>[];

    if (song.hash.isNotEmpty) {
      try {
        final res = await _directRequest(
          baseUrl: 'https://lyrics.kugou.com',
          url: '/v1/search',
          method: 'GET',
          clearDefaultParams: true,
          params: {
            'album_audio_id': int.tryParse(song.albumAudioId) ?? 0,
            'appid': KugouCrypto.liteAppid,
            'clientver': KugouCrypto.liteClientver,
            'duration': durationMs,
            'hash': song.hash,
            'keyword': '',
            'lrctxt': 1,
            'man': 'no',
          },
        );
        candidates = readCandidates(_asMap(res.data));
      } catch (_) {}
    }

    if (!hasValid(candidates)) {
      final keyword = '${song.title} ${song.artist}'.trim();
      if (keyword.isNotEmpty) {
        try {
          final res = await _directRequest(
            baseUrl: 'https://lyrics.kugou.com',
            url: '/v1/search',
            method: 'GET',
            clearDefaultParams: true,
            params: {
              'album_audio_id': 0,
              'appid': KugouCrypto.liteAppid,
              'clientver': KugouCrypto.liteClientver,
              'duration': durationMs,
              'hash': '',
              'keyword': keyword,
              'lrctxt': 1,
              'man': 'no',
            },
          );
          candidates = readCandidates(_asMap(res.data));
        } catch (_) {}
      }
    }

    Map<String, dynamic>? picked;
    for (final c in candidates) {
      if ((c['id']?.toString().isNotEmpty ?? false) &&
          (c['accesskey']?.toString().isNotEmpty ?? false)) {
        picked = c;
        break;
      }
    }
    if (picked == null) return '';

    final res = await _directRequest(
      baseUrl: 'https://lyrics.kugou.com',
      url: '/download',
      method: 'GET',
      params: {
        'ver': 1,
        'client': 'android',
        'id': picked['id'],
        'accesskey': picked['accesskey'],
        'fmt': 'lrc',
        'charset': 'utf8',
      },
    );
    final body = _asMap(res.data);
    final payload = body['data'] is Map ? _asMap(body['data']) : body;
    final content = (payload['content'] ?? '').toString();
    if (content.isEmpty) return '';
    final contentType = int.tryParse(payload['contenttype']?.toString() ?? '');
    if (contentType == 0) {
      return KugouCrypto.decodeKrcLyrics(content);
    }
    return _decodeBase64Utf8(content);
  }

  // ---------- 8. 登录与账号资料 ----------

  void _mergeLoginDataFields(Map<String, dynamic> data) {
    final inner = _asMap(data['data']);
    void setIf(String k, dynamic v) {
      if (v != null && v.toString().isNotEmpty) setCookiePair(k, v.toString());
    }

    setIf('token', inner['token'] ?? data['token']);
    setIf('userid', inner['userid'] ?? data['userid']);
    setIf('t1', inner['t1']);
    setIf('vip_token', inner['vip_token']);
    setIf('vip_type', inner['vip_type']);
  }

  List<AccountCandidate> _extractAccountCandidates(Map<String, dynamic> data) {
    final inner = data['data'] is Map ? _asMap(data['data']) : data;
    final nestedData = _asMap(inner['data']);
    final lists = <dynamic>[
      inner['list'],
      inner['info'],
      inner['info_list'],
      inner['users'],
      inner['user_list'],
      inner['accounts'],
      nestedData['list'],
      nestedData['info_list'],
    ];
    for (final list in lists) {
      if (list is! List || list.isEmpty) continue;
      final out = <AccountCandidate>[];
      for (final item in list.whereType<Map>()) {
        final row = _asMap(item);
        final uid = (row['userid'] ?? row['user_id'] ?? row['uid'] ?? '').toString();
        if (uid.isEmpty) continue;
        var pic = (row['pic'] ?? row['user_pic'] ?? row['avatar'] ?? row['headimg'] ?? '')
            .toString();
        if (pic.contains('{size}')) pic = pic.replaceAll('{size}', '120');
        pic = secureImageUrl(pic);
        final nick =
            (row['nickname'] ?? row['nick_name'] ?? row['username'] ?? row['name'] ?? uid)
                .toString();
        out.add(AccountCandidate(userid: uid, nickname: nick, pic: pic));
      }
      if (out.isNotEmpty) return out;
    }
    return const [];
  }

  bool _bodyHasToken(Map<String, dynamic> body) {
    final inner = _asMap(body['data']);
    return (inner['token']?.toString().isNotEmpty ?? false) ||
        (body['token']?.toString().isNotEmpty ?? false);
  }

  Future<void> sendCaptcha(String mobile) async {
    try {
      final res = await _directRequest(
        baseUrl: 'http://login.user.kugou.com',
        url: '/v7/send_mobile_code',
        method: 'POST',
        data: {
          'businessid': 5,
          'mobile': mobile,
          'plat': 3,
        },
      );
      final body = _asMap(res.data);
      final errCode = int.tryParse((body['error_code'] ?? body['errcode'])?.toString() ?? '');
      if (int.tryParse(body['status']?.toString() ?? '') == 0 ||
          (errCode != null && errCode != 0)) {
        throw Exception(_apiFailMessage(body, '验证码发送失败'));
      }
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '验证码发送失败'));
    }
  }

  Future<CredentialLoginResult> loginCellphone(
    String mobile,
    String code, {
    String? userid,
  }) async {
    _ensureDeviceIdentity();
    final dateTime = DateTime.now().millisecondsSinceEpoch;
    final encrypt = KugouCrypto.aesEncrypt({'mobile': mobile, 'code': code});
    final maskedMobile = mobile.length >= 11
        ? '${mobile.substring(0, 2)}*****${mobile.substring(10, 11)}'
        : mobile;
    final dfid = _cookie('dfid').isNotEmpty ? _cookie('dfid') : KugouCrypto.randomString(24);
    final t2 = KugouCrypto.aesEncrypt(
      '${_cookie('KUGOU_API_GUID')}|0f607264fc6318a92b9e13c65db7cd3c|'
      '${_cookie('KUGOU_API_MAC')}|${_cookie('KUGOU_API_DEV')}|$dateTime',
      key: KugouCrypto.liteT2Key,
      iv: KugouCrypto.liteT2Iv,
    ).str;
    final t1 = KugouCrypto.aesEncrypt(
      '|$dateTime',
      key: KugouCrypto.liteT1Key,
      iv: KugouCrypto.liteT1Iv,
    ).str;

    final dataMap = <String, dynamic>{
      'plat': 1,
      'support_multi': 1,
      't1': t1,
      't2': t2,
      'clienttime_ms': dateTime,
      'mobile': maskedMobile,
      'key': KugouCrypto.signParamsKey(dateTime),
      'pk': KugouCrypto.rsaEncryptRaw({'clienttime_ms': dateTime, 'key': encrypt.key})
          .toUpperCase(),
      'params': encrypt.str,
      if (userid != null && userid.isNotEmpty) 'userid': userid,
      'dfid': dfid,
      'dev': _cookie('KUGOU_API_DEV'),
      'gitversion': '5f0b7c4',
    };

    try {
      final res = await _directRequest(
        baseUrl: 'https://loginserviceretry.kugou.com',
        url: '/v7/login_by_verifycode',
        method: 'POST',
        data: dataMap,
        headers: const {
          'support-calm': '1',
          'User-Agent': 'Android16-1070-11440-130-0-LOGIN-wifi',
        },
        overrideDfid: dfid,
      );
      final body = _asMap(res.data);

      // 解密 secu_params 获取真正的 token
      if (int.tryParse(body['status']?.toString() ?? '') == 1) {
        final inner = _asMap(body['data']);
        final secu = inner['secu_params']?.toString() ?? '';
        if (secu.isNotEmpty) {
          final decoded = KugouCrypto.aesDecrypt(secu, encrypt.key);
          if (decoded is Map) {
            body['data'] = {...inner, ..._asMap(decoded)};
          } else if (decoded is String && decoded.isNotEmpty) {
            body['data'] = {...inner, 'token': decoded};
          }
        }
      }

      final errCode = int.tryParse((body['error_code'] ?? body['errcode'])?.toString() ?? '');
      final status = int.tryParse(body['status']?.toString() ?? '');
      final candidates = _extractAccountCandidates(body);
      final hasToken = _bodyHasToken(body);

      if (hasToken && status != 0) {
        return CredentialLoginResult(choose: false, data: body);
      }
      if (candidates.isNotEmpty && (userid == null || userid.isEmpty)) {
        return CredentialLoginResult(choose: true, data: body, candidates: candidates);
      }
      if (status == 0 || (errCode != null && errCode != 0)) {
        throw Exception(_apiFailMessage(body, '验证码登录失败'));
      }
      if (hasToken) return CredentialLoginResult(choose: false, data: body);
      if (candidates.isNotEmpty) {
        return CredentialLoginResult(choose: true, data: body, candidates: candidates);
      }
      throw Exception(_apiFailMessage(body, '验证码登录失败'));
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '验证码登录失败'));
    }
  }

  Future<void> refreshLoginToken() async {
    _ensureDeviceIdentity();
    final dateNow = DateTime.now().millisecondsSinceEpoch;
    final token = _cookie('token');
    final userid = _cookie('userid', '0');
    if (token.isEmpty) return;

    final p3 = KugouCrypto.aesEncrypt(
      {'clienttime': dateNow ~/ 1000, 'token': token},
      key: KugouCrypto.liteTokenKey,
      iv: KugouCrypto.liteTokenIv,
    ).str;
    final encryptParams = KugouCrypto.aesEncrypt(<String, dynamic>{});
    final pk = KugouCrypto.rsaEncryptRaw({
      'clienttime_ms': dateNow,
      'key': encryptParams.key,
    });
    final t2 = KugouCrypto.aesEncrypt(
      '${_cookie('KUGOU_API_GUID')}|0f607264fc6318a92b9e13c65db7cd3c|'
      '${_cookie('KUGOU_API_MAC')}|${_cookie('KUGOU_API_DEV')}|$dateNow',
      key: KugouCrypto.liteT2Key,
      iv: KugouCrypto.liteT2Iv,
    ).str;
    final prevT1 = _cookie('t1');
    final t1 = KugouCrypto.aesEncrypt(
      prevT1.isNotEmpty ? '$prevT1|$dateNow' : '|$dateNow',
      key: KugouCrypto.liteT1Key,
      iv: KugouCrypto.liteT1Iv,
    ).str;

    try {
      final res = await _directRequest(
        baseUrl: 'http://login.user.kugou.com',
        url: '/v5/login_by_token',
        method: 'POST',
        data: {
          'dfid': _cookie('dfid', '-'),
          'p3': p3,
          'plat': 1,
          't1': t1,
          't2': t2,
          't3': 'MCwwLDAsMCwwLDAsMCwwLDA=',
          'pk': pk,
          'params': encryptParams.str,
          'userid': userid,
          'clienttime_ms': dateNow,
          'dev': _cookie('KUGOU_API_DEV'),
        },
      );
      final body = _asMap(res.data);
      if (int.tryParse(body['status']?.toString() ?? '') != 1) return;
      final inner = _asMap(body['data']);
      final secu = inner['secu_params']?.toString() ?? '';
      if (secu.isNotEmpty) {
        final decoded = KugouCrypto.aesDecrypt(secu, encryptParams.key);
        if (decoded is Map) {
          body['data'] = {...inner, ..._asMap(decoded)};
        } else if (decoded is String && decoded.isNotEmpty) {
          body['data'] = {...inner, 'token': decoded};
        }
      }
      _mergeLoginDataFields(body);
    } catch (_) {}
  }

  Future<FinalizeLoginResult> finalizeCredentialLogin(Map<String, dynamic> data) async {
    _mergeLoginDataFields(data);
    if (!hasLoginToken) {
      return FinalizeLoginResult(
        ok: false,
        warning: _apiFailMessage(data, '登录失败，未拿到登录凭证'),
      );
    }
    await refreshLoginToken();
    return const FinalizeLoginResult(ok: true);
  }

  Future<UserDetail> fetchUserDetail() async {
    final token = _cookie('token');
    final userid = int.tryParse(_cookie('userid')) ?? 0;
    final clienttime = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final pk = KugouCrypto.rsaEncryptRaw({'token': token, 'clienttime': clienttime})
        .toUpperCase();

    try {
      final res = await _directRequest(
        url: '/v3/get_my_info',
        method: 'POST',
        params: const {'plat': 1},
        data: {
          'visit_time': clienttime,
          'usertype': 1,
          'p': pk,
          'userid': userid,
        },
        headers: const {'x-router': 'usercenter.kugou.com'},
      );
      final body = _asMap(res.data);
      final inner = body['data'] is Map ? _asMap(body['data']) : body;
      final nickname = (inner['nickname'] ??
              inner['nick_name'] ??
              inner['username'] ??
              inner['user_name'] ??
              '')
          .toString();
      var pic = (inner['pic'] ??
              inner['user_pic'] ??
              inner['userpic'] ??
              inner['avatar'] ??
              inner['headimg'] ??
              '')
          .toString();
      if (pic.contains('{size}')) pic = pic.replaceAll('{size}', '240');
      pic = secureImageUrl(pic);
      final uid = (inner['userid'] ?? inner['user_id'] ?? getStoredUserid()).toString();
      final gender = int.tryParse((inner['sex'] ?? inner['gender'])?.toString() ?? '') ?? 0;
      const flags = [
        'is_new_user',
        'is_new',
        'new_user',
        'need_set_profile',
        'need_complete_info',
      ];
      final isNew = flags.any((k) => int.tryParse(inner[k]?.toString() ?? '') == 1) ||
          (inner.containsKey('profile_completed') &&
              int.tryParse(inner['profile_completed']?.toString() ?? '') == 0);
      return UserDetail(
        nickname: nickname,
        pic: pic,
        userid: uid,
        gender: gender,
        isNew: isNew,
      );
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '获取账号信息失败'));
    }
  }

  Future<void> updateUserProfile({String? nickname, int? sex, String? photo}) async {
    final fields = <String, String>{};
    if (nickname != null && nickname.isNotEmpty) fields['nickname'] = nickname;
    if (sex != null) fields['sex'] = '$sex';
    if (photo != null && photo.isNotEmpty) fields['photo'] = photo;
    if (fields.isEmpty) return;

    final token = _cookie('token');
    final userid = int.tryParse(_cookie('userid')) ?? 0;
    final mid = _cookie('KUGOU_API_MID');
    final clienttime = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    try {
      final res = await _directRequest(
        baseUrl: 'http://update.user.kugou.com',
        url: '/v1/update_userinfo',
        method: 'POST',
        clearDefaultParams: true,
        notSignature: true,
        data: {
          'clienttime': clienttime,
          'appid': KugouCrypto.liteAppid,
          'clientver': KugouCrypto.liteClientver,
          'mid': mid,
          'uuid': '-',
          'userid': userid,
          'key': KugouCrypto.signParamsKey(clienttime),
          'p': KugouCrypto.rsaEncryptRaw(
            jsonEncode({'clienttime': clienttime, 'token': token}),
          ).toUpperCase(),
          'data': fields,
        },
      );
      final body = _asMap(res.data);
      if (int.tryParse(body['status']?.toString() ?? '') == 0) {
        throw Exception(_apiFailMessage(body, '保存资料失败'));
      }
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '保存资料失败'));
    }
  }

  Future<void> updateUserAvatar(String imgFileDataUrl) async {
    final idx = imgFileDataUrl.indexOf(',');
    final b64 = (idx > 0 ? imgFileDataUrl.substring(idx + 1) : imgFileDataUrl)
        .replaceAll(RegExp(r'\s+'), '');
    final bytes = base64Decode(b64);

    final now = DateTime.now();
    final ymd =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final uploadMd5 = KugouCrypto.md5Hex('${ymd}hewry678WEK23D');

    try {
      final form = FormData.fromMap({
        'type': 'kugouicon',
        'md5': uploadMd5,
        'file': MultipartFile.fromBytes(bytes, filename: 'avatar.jpg'),
      });
      final uploadRes = await _dio.post<dynamic>(
        'http://imgphp.kugou.com/imageupload/post.php',
        data: form,
      );
      final body = _asMap(uploadRes.data);
      final names = body['FileName'];
      final fileName = (names is List && names.isNotEmpty) ? names.first.toString() : '';
      if (body['IsSuccess'] != true || fileName.isEmpty) {
        throw Exception('头像上传失败');
      }
      await updateUserProfile(photo: fileName);
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '头像上传失败'));
    }
  }

  // ---------- 9. 歌单（cloudlist.service.kugou.com） ----------

  Future<List<PlaylistItem>> fetchUserPlaylists({int page = 1, int pagesize = 30}) async {
    final userid = int.tryParse(_cookie('userid')) ?? 0;
    final token = _cookie('token');
    final size = pagesize > 30 ? 30 : pagesize;

    try {
      final res = await _directRequest(
        url: '/v7/get_all_list',
        method: 'POST',
        params: {'plat': 1, 'userid': userid, 'token': token},
        data: {
          'userid': userid,
          'token': token,
          'total_ver': 979,
          'type': 2,
          'page': page,
          'pagesize': size,
        },
        headers: const {'x-router': 'cloudlist.service.kugou.com'},
      );
      final body = _asMap(res.data);
      final errCode = int.tryParse(body['error_code']?.toString() ?? '');
      if (int.tryParse(body['status']?.toString() ?? '') == 0 ||
          (errCode != null && errCode != 0)) {
        throw Exception(_apiFailMessage(body, '拉取歌单失败'));
      }
      return _extractArrayPayload(body).map(PlaylistItem.fromRaw).toList();
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '拉取歌单失败'));
    }
  }

  Future<List<SongItem>> fetchPlaylistTracks({
    String? listid,
    String? globalCollectionId,
    int type = 0,
    int page = 1,
    int pagesize = 300,
  }) async {
    final userid = _cookie('userid', '0');
    final token = _cookie('token', '0');

    try {
      Response<dynamic> res;
      if (listid != null && listid.isNotEmpty) {
        res = await _directRequest(
          url: '/v4/get_list_all_file_v3',
          method: 'POST',
          data: {
            'listid': listid,
            'userid': userid,
            'type': type,
            'page': page,
            'pagesize': pagesize,
            'area_code': 1,
            'allplatform': 1,
            'show_cover': 1,
            'token': token,
          },
          headers: const {'x-router': 'cloudlist.service.kugou.com'},
        );
      } else if (globalCollectionId != null && globalCollectionId.isNotEmpty) {
        res = await _directRequest(
          url: '/pubsongs/v2/get_other_list_file_nofilt',
          method: 'GET',
          params: {
            'area_code': 1,
            'begin_idx': (page - 1) * pagesize,
            'plat': 1,
            'type': 1,
            'mode': 1,
            'personal_switch': 1,
            'extend_fields': 'abtags,hot_cmt,popularization',
            'pagesize': pagesize,
            'global_collection_id': globalCollectionId,
          },
        );
      } else {
        throw Exception('缺少歌单 ID');
      }

      final body = _asMap(res.data);
      final errCode = int.tryParse(body['error_code']?.toString() ?? '');
      if (int.tryParse(body['status']?.toString() ?? '') == 0 ||
          (errCode != null && errCode != 0)) {
        throw Exception(_apiFailMessage(body, '拉取歌单歌曲失败'));
      }
      return _extractArrayPayload(body).map((x) {
        final nested = x['songinfo'] is Map
            ? _asMap(x['songinfo'])
            : (x['base'] is Map
                ? _asMap(x['base'])
                : (x['song'] is Map ? _asMap(x['song']) : null));
        final merged = nested != null ? {...nested, ...x} : Map<String, dynamic>.from(x);
        if (merged['songname'] == null && merged['name'] != null) {
          merged['songname'] = merged['name'];
        }
        return SongItem.fromRaw(merged);
      }).toList();
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '拉取歌单歌曲失败'));
    }
  }

  Future<void> addSongToPlaylist(String listid, SongItem song) async {
    if (song.hash.isEmpty) throw Exception('这首歌缺少 hash，无法添加到歌单');
    final userid = int.tryParse(_cookie('userid')) ?? 0;
    final token = _cookie('token');
    final clienttime = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    try {
      final res = await _directRequest(
        url: '/cloudlist.service/v6/add_song',
        method: 'POST',
        params: {
          'last_time': clienttime,
          'last_area': 'gztx',
          'userid': userid,
          'token': token,
        },
        data: {
          'userid': userid,
          'token': token,
          'listid': listid,
          'list_ver': 0,
          'type': 0,
          'slow_upload': 1,
          'scene': 'false;null',
          'data': [
            {
              'number': 1,
              'name': song.title,
              'hash': song.hash,
              'size': 0,
              'sort': 0,
              'timelen': 0,
              'bitrate': 0,
              'album_id': int.tryParse(song.albumId) ?? 0,
              'mixsongid': int.tryParse(song.albumAudioId) ?? 0,
            },
          ],
        },
      );
      final body = _asMap(res.data);
      final errCode = int.tryParse(body['error_code']?.toString() ?? '');
      if (int.tryParse(body['status']?.toString() ?? '') == 0 ||
          (errCode != null && errCode != 0)) {
        throw Exception(_apiFailMessage(body, '添加到歌单失败'));
      }
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '添加到歌单失败'));
    }
  }

  Future<void> removePlaylistTracks(String listid, int fileid) async {
    if (listid.isEmpty || fileid <= 0) throw Exception('缺少歌单或文件 ID，无法删除');
    final userid = int.tryParse(_cookie('userid')) ?? 0;
    final token = _cookie('token');

    try {
      final res = await _directRequest(
        url: '/v4/delete_songs',
        method: 'POST',
        data: {
          'listid': listid,
          'userid': userid,
          'data': [
            {'fileid': fileid},
          ],
          'type': 0,
          'token': token,
          'list_ver': 0,
        },
        headers: const {'x-router': 'cloudlist.service.kugou.com'},
      );
      final body = _asMap(res.data);
      final errCode = int.tryParse(body['error_code']?.toString() ?? '');
      if (int.tryParse(body['status']?.toString() ?? '') == 0 ||
          (errCode != null && errCode != 0)) {
        throw Exception(_apiFailMessage(body, '从歌单删除失败'));
      }
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '从歌单删除失败'));
    }
  }

  // ---------- 10. 酷狗概念版 VIP（直连 gateway.kugou.com / kugouvip.kugou.com） ----------

  Future<Map<String, dynamic>> claimDayVip(String receiveDay) async {
    try {
      final res = await _directRequest(
        url: '/youth/v1/recharge/receive_vip_listen_song',
        method: 'POST',
        params: {'source_id': 90139, 'receive_day': receiveDay},
        headers: const {'content-type': 'application/x-www-form-urlencoded'},
      );
      return _asMap(res.data);
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '领取失败'));
    }
  }

  Future<Map<String, dynamic>> upgradeDayVip() async {
    try {
      final res = await _directRequest(
        url: '/youth/v1/listen_song/upgrade_vip_reward',
        method: 'POST',
        params: {
          'kugouid': int.tryParse(_cookie('userid')) ?? 0,
          'ad_type': 1,
        },
      );
      return _asMap(res.data);
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '升级失败'));
    }
  }

  Future<Map<String, dynamic>> reportYouthAdPlay() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      final res = await _directRequest(
        url: '/youth/v1/ad/play_report',
        method: 'POST',
        data: {
          'ad_id': 12307537187,
          'play_end': now,
          'play_start': now - 30000,
        },
      );
      return _asMap(res.data);
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '广告上报失败'));
    }
  }

  Future<Map<String, dynamic>> fetchUserVipDetail() async {
    try {
      final res = await _directRequest(
        baseUrl: 'https://kugouvip.kugou.com',
        url: '/v1/get_union_vip',
        method: 'GET',
        params: const {'busi_type': 'concept'},
      );
      return _asMap(res.data);
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '查询会员失败'));
    }
  }

  Future<Map<String, dynamic>> fetchYouthUnionVip() async {
    try {
      final res = await _directRequest(
        baseUrl: 'https://kugouvip.kugou.com',
        url: '/v1/get_union_vip',
        method: 'GET',
        params: const {
          'busi_type': 'concept',
          'opt_product_types': 'dvip,qvip',
          'product_type': 'svip',
        },
      );
      return _asMap(res.data);
    } on DioException catch (e) {
      throw Exception(_dioErrorMessage(e, '查询会员失败'));
    }
  }
}
