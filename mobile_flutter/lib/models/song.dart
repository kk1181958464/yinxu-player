final _audioFileRe = RegExp(
  r'\.(mp3|flac|m4a|wav|ape|ogg|aac|wma)\s*$',
  caseSensitive: false,
);

String secureImageUrl(String url) {
  if (url.isEmpty) return '';
  if (url.startsWith('//')) return 'https:$url';
  return url.replaceFirst(RegExp(r'^http://', caseSensitive: false), 'https://');
}

String coverAtSize(String url, int size) {
  if (url.isEmpty) return '';
  return secureImageUrl(url)
      .replaceAll('{size}', '$size')
      .replaceFirst('/240/', '/$size/');
}

({String artist, String title}) _splitFileName(String value) {
  final stem = value.replaceFirst(_audioFileRe, '').trim();
  final idx = stem.indexOf(' - ');
  if (idx > 0) {
    return (
      artist: stem.substring(0, idx).trim(),
      title: stem.substring(idx + 3).trim(),
    );
  }
  return (artist: '', title: stem);
}

class SongItem {
  final String hash;
  final String? hqHash;
  final String albumId;
  final String albumAudioId;
  final String? songname;
  final String? filename;
  final String? authorName;
  final String? albumName;
  String albumCover;
  final int durationSeconds;
  final String mvHash;
  final int fileid;
  final int collecttime;
  final String publishDate;

  SongItem({
    required this.hash,
    this.hqHash,
    this.albumId = '0',
    this.albumAudioId = '0',
    this.songname,
    this.filename,
    this.authorName,
    this.albumName,
    this.albumCover = '',
    this.durationSeconds = 0,
    this.mvHash = '',
    this.fileid = 0,
    this.collecttime = 0,
    this.publishDate = '',
  });

  factory SongItem.fromRaw(Map<String, dynamic> raw) {
    final transParam = raw['trans_param'];
    final unionCover =
        transParam is Map ? (transParam['union_cover']?.toString() ?? '') : '';
    final rawCover = _firstNonEmpty([
      raw['album_cover'],
      raw['album_sizable_cover'],
      raw['AlbumImage'],
      raw['Image'],
      raw['cover'],
      unionCover,
    ]);

    final hash = _firstNonEmpty([
      raw['hash'],
      raw['FileHash'],
      raw['hash_128'],
      raw['HQFileHash'],
    ]);
    final hqHash = _firstNonEmpty([
      raw['HQFileHash'],
      raw['hqhash'],
      raw['hq_file_hash'],
    ]);

    String singerNames = '';
    final singerInfo = raw['singerinfo'];
    if (singerInfo is List) {
      singerNames = singerInfo
          .whereType<Map>()
          .map((e) => (e['name'] ?? '').toString().trim())
          .where((s) => s.isNotEmpty)
          .join('、');
    }

    final albumInfo = raw['albuminfo'];
    final albumInfoName =
        albumInfo is Map ? (albumInfo['name']?.toString() ?? '') : '';

    final rawName = (raw['name'] ?? '').toString();
    final declaredName = _firstNonEmpty([
      raw['songname'],
      raw['SongName'],
      raw['song_name'],
      rawName,
    ]);
    final looksLikeFile =
        _audioFileRe.hasMatch(declaredName) || _audioFileRe.hasMatch(rawName);
    final filename = _firstNonEmpty([
      raw['filename'],
      raw['FileName'],
      raw['Filename'],
      if (looksLikeFile) declaredName,
    ]);

    final author = _firstNonEmpty([
      raw['author_name'],
      raw['SingerName'],
      raw['singername'],
      raw['AuthorName'],
      singerNames,
    ]);
    final album = _firstNonEmpty([
      raw['album_name'],
      raw['AlbumName'],
      albumInfoName,
    ]);

    final rawDuration = _parseNum(
      raw['duration'] ?? raw['Duration'] ?? raw['timelength'] ?? raw['timelen'],
    );
    final durationSec = rawDuration <= 0
        ? 0
        : (rawDuration > 1000 ? (rawDuration / 1000).round() : rawDuration.round());

    String mvFromList = '';
    final mvdata = raw['mvdata'];
    if (mvdata is List && mvdata.isNotEmpty && mvdata.first is Map) {
      mvFromList = ((mvdata.first as Map)['hash'] ?? '').toString();
    }
    final mvHash = _firstNonEmpty([
      raw['video_hash'],
      raw['mvhash'],
      raw['MvHash'],
      raw['mv_hash'],
      mvFromList,
    ]);

    final albumId = _firstNonEmpty([raw['album_id'], raw['AlbumID']], fallback: '0');
    final albumAudioId = _firstNonEmpty([
      raw['MixSongID'],
      raw['mixsongid'],
      raw['mix_song_id'],
      raw['album_audio_id'],
    ], fallback: '0');

    final cover = rawCover.isEmpty
        ? ''
        : secureImageUrl(rawCover.replaceAll('{size}', '240'));

    return SongItem(
      hash: hash,
      hqHash: hqHash.isEmpty ? null : hqHash,
      albumId: albumId,
      albumAudioId: albumAudioId,
      songname: declaredName.isEmpty ? null : declaredName,
      filename: filename.isEmpty ? null : filename,
      authorName: author.isEmpty ? null : author,
      albumName: album.isEmpty ? null : album,
      albumCover: cover,
      durationSeconds: durationSec,
      mvHash: mvHash,
      fileid: _parseNum(raw['fileid']).toInt(),
      collecttime: _parseNum(raw['collecttime']).toInt(),
      publishDate: (raw['publish_date'] ?? '').toString(),
    );
  }

  String get title {
    final declared = songname ?? '';
    final fn = filename ?? '';
    final source = declared.isNotEmpty ? declared : fn;
    if (source.isEmpty) return '未知歌曲';
    final isFile = _audioFileRe.hasMatch(source) || (fn.isNotEmpty && source == fn);
    if (isFile) {
      final parsed = _splitFileName(source);
      if (parsed.title.isNotEmpty) return parsed.title;
    }
    return source;
  }

  String get artist {
    if (authorName != null && authorName!.isNotEmpty) return authorName!;
    final source = (filename?.isNotEmpty == true ? filename! : songname) ?? '';
    if (source.isEmpty) return '未知艺人';
    final isFile =
        _audioFileRe.hasMatch(source) || (filename != null && source == filename);
    if (isFile) {
      final parsed = _splitFileName(source);
      if (parsed.artist.isNotEmpty) return parsed.artist;
    }
    return '未知艺人';
  }

  String get cover => albumCover;

  String get album => albumName ?? '';

  String get key => hash.isNotEmpty ? hash : '$title::$artist';

  static String _firstNonEmpty(List<dynamic> values, {String fallback = ''}) {
    for (final v in values) {
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isNotEmpty && s != 'null') return s;
    }
    return fallback;
  }

  static double _parseNum(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.isFinite ? value.toDouble() : 0;
    return double.tryParse(value.toString()) ?? 0;
  }
}
