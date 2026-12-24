import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/lyric_line.dart';
import '../models/song.dart';
import '../services/audio_handler.dart';
import '../services/kugou_api.dart';

enum PlayMode { order, shuffle, one }

class _CachedUrl {
  final String url;
  final int expiresAtMs;
  const _CachedUrl(this.url, this.expiresAtMs);
}

class PlayerProvider extends ChangeNotifier {
  static const _qualityKey = 'kugou_audio_quality';
  static const _playModeKey = 'kugou_play_mode';
  static const _recentKey = 'kugou_recent_played';
  static const _unavailableKey = 'kugou_unavailable_songs';
  static const _urlCacheTtlMs = 20 * 60 * 1000;
  static const _maxUrlCache = 80;
  static const _maxLyricCache = 80;
  static const _maxRecent = 300;

  final KugouApi api;
  final YinxuAudioHandler audioHandler;
  final SharedPreferences prefs;
  final Random _rng = Random();

  List<SongItem> queue = [];
  int currentIndex = -1;
  bool playing = false;
  bool loading = false;
  String error = '';
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  int quality = 128;
  PlayMode playMode = PlayMode.order;
  final Set<String> unavailable = {};
  List<String> _recentPlayed = [];

  final List<int> _shuffleBack = [];
  final List<int> _shuffleUpcoming = [];
  final Map<String, _CachedUrl> _urlCache = {};
  final Map<String, Future<String>> _urlInflight = {};
  final Map<String, List<LyricLine>> _lyricCache = {};
  final Map<String, Future<List<LyricLine>>> _lyricInflight = {};

  int _requestId = 0;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlaybackState>? _stateSub;

  PlayerProvider({
    required this.api,
    required this.audioHandler,
    required this.prefs,
  }) {
    _loadPrefs();
    _bindHandler();
  }

  SongItem? get currentSong =>
      (currentIndex >= 0 && currentIndex < queue.length) ? queue[currentIndex] : null;

  bool isUnavailable(SongItem song) => unavailable.contains(song.key);

  bool isCurrentSong(SongItem song) {
    final cur = currentSong;
    return cur != null && cur.key == song.key;
  }

  String get playModeLabel {
    switch (playMode) {
      case PlayMode.order:
        return '顺序播放';
      case PlayMode.shuffle:
        return '随机播放';
      case PlayMode.one:
        return '单曲循环';
    }
  }

  void _loadPrefs() {
    final q = prefs.getInt(_qualityKey);
    if (q == 320 || q == 128) quality = q!;

    final modeStr = prefs.getString(_playModeKey);
    if (modeStr == 'shuffle') {
      playMode = PlayMode.shuffle;
    } else if (modeStr == 'one') {
      playMode = PlayMode.one;
    } else {
      playMode = PlayMode.order;
    }

    try {
      final rawRecent = prefs.getString(_recentKey);
      if (rawRecent != null && rawRecent.isNotEmpty) {
        final decoded = jsonDecode(rawRecent);
        if (decoded is List) {
          _recentPlayed = decoded.map((e) => e.toString()).take(_maxRecent).toList();
        }
      }
    } catch (_) {}

    try {
      final rawUnavail = prefs.getString(_unavailableKey);
      if (rawUnavail != null && rawUnavail.isNotEmpty) {
        final decoded = jsonDecode(rawUnavail);
        if (decoded is List) {
          unavailable.addAll(decoded.map((e) => e.toString()));
        }
      }
    } catch (_) {}
  }

  void _bindHandler() {
    audioHandler.setLoopOne(playMode == PlayMode.one);

    audioHandler.onTrackCompleted = () async {
      await _handleTrackCompleted();
    };
    audioHandler.onSkipNext = () async {
      await next();
    };
    audioHandler.onSkipPrevious = () async {
      await prev();
    };
    audioHandler.onPlayRequestedWhenEmpty = () async {
      if (currentSong != null) {
        await _playIndex(currentIndex, auto: false);
      }
    };

    _posSub = audioHandler.player.positionStream.listen((pos) {
      if ((pos - position).abs() >= const Duration(milliseconds: 120) || pos == Duration.zero) {
        position = pos;
        notifyListeners();
      }
    });

    _durSub = audioHandler.player.durationStream.listen((dur) {
      if (dur != null && dur > Duration.zero && dur != duration) {
        duration = dur;
        notifyListeners();
      }
    });

    _stateSub = audioHandler.playbackState.listen((state) {
      final nextPlaying = state.playing;
      final nextLoading = state.processingState == AudioProcessingState.loading ||
          state.processingState == AudioProcessingState.buffering;
      if (nextPlaying != playing || nextLoading != loading) {
        playing = nextPlaying;
        loading = nextLoading;
        notifyListeners();
      }
    });
  }

  MediaItem _toMediaItem(SongItem song) {
    final art = song.cover.isNotEmpty ? coverAtSize(song.cover, 480) : '';
    return MediaItem(
      id: song.key,
      title: song.title,
      artist: song.artist,
      album: song.album.isNotEmpty ? song.album : '音序',
      duration: song.durationSeconds > 0 ? Duration(seconds: song.durationSeconds) : null,
      artUri: art.isNotEmpty ? Uri.tryParse(art) : null,
    );
  }

  void _recordPlayed(SongItem song) {
    final k = song.key;
    _recentPlayed.remove(k);
    _recentPlayed.insert(0, k);
    if (_recentPlayed.length > _maxRecent) {
      _recentPlayed = _recentPlayed.sublist(0, _maxRecent);
    }
    prefs.setString(_recentKey, jsonEncode(_recentPlayed));
  }

  void _markUnavailable(SongItem song) {
    if (unavailable.add(song.key)) {
      prefs.setString(_unavailableKey, jsonEncode(unavailable.toList()));
    }
  }

  void _clearUnavailable(SongItem song) {
    if (unavailable.remove(song.key)) {
      prefs.setString(_unavailableKey, jsonEncode(unavailable.toList()));
    }
  }

  void _resetShuffleDeck() {
    _shuffleBack.clear();
    _shuffleUpcoming.clear();
  }

  void _fisherYates(List<int> list) {
    for (var i = list.length - 1; i > 0; i--) {
      final j = _rng.nextInt(i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
  }

  List<int> _buildShuffleOrder(int excludeIndex) {
    if (queue.length <= 1) return [];
    final recentRank = <String, int>{};
    for (var i = 0; i < _recentPlayed.length; i++) {
      recentRank[_recentPlayed[i]] = i;
    }

    final unplayed = <int>[];
    final recent = <({int idx, int rank})>[];
    final blocked = <int>[];

    for (var i = 0; i < queue.length; i++) {
      if (i == excludeIndex) continue;
      final song = queue[i];
      if (isUnavailable(song)) {
        blocked.add(i);
        continue;
      }
      final rank = recentRank[song.key];
      if (rank == null) {
        unplayed.add(i);
      } else {
        recent.add((idx: i, rank: rank));
      }
    }

    _fisherYates(unplayed);
    // 越久没听过的排在越前面，同桶内轻微随机
    recent.sort((a, b) => b.rank.compareTo(a.rank));
    final recentIndices = recent.map((e) => e.idx).toList();
    for (var i = 0; i < recentIndices.length; i += 4) {
      final end = (i + 4).clamp(0, recentIndices.length);
      final sub = recentIndices.sublist(i, end);
      _fisherYates(sub);
      recentIndices.setRange(i, end, sub);
    }

    return [...unplayed, ...recentIndices, ...blocked];
  }

  void _ensureShuffleDeck() {
    if (_shuffleUpcoming.isEmpty && queue.length > 1) {
      _shuffleUpcoming.addAll(_buildShuffleOrder(currentIndex));
    }
  }

  List<int> _peekNextIndices(int count) {
    if (queue.isEmpty) return const [];
    if (playMode == PlayMode.one) return const [];
    if (playMode == PlayMode.shuffle) {
      _ensureShuffleDeck();
      return _shuffleUpcoming.take(count).toList();
    }
    final result = <int>[];
    for (var step = 1; step <= count && step < queue.length; step++) {
      result.add((currentIndex + step) % queue.length);
    }
    return result;
  }

  int _pickNextIndex({required bool auto}) {
    if (queue.isEmpty) return -1;
    if (queue.length == 1) return 0;
    if (auto && playMode == PlayMode.one) return currentIndex;
    if (playMode == PlayMode.shuffle) {
      if (currentIndex >= 0) _shuffleBack.add(currentIndex);
      if (_shuffleBack.length > 100) _shuffleBack.removeAt(0);
      _ensureShuffleDeck();
      if (_shuffleUpcoming.isNotEmpty) {
        return _shuffleUpcoming.removeAt(0);
      }
    }
    return (currentIndex + 1) % queue.length;
  }

  int _pickPrevIndex() {
    if (queue.isEmpty) return -1;
    if (queue.length == 1) return 0;
    if (playMode == PlayMode.shuffle) {
      if (_shuffleBack.isNotEmpty) {
        final prevIdx = _shuffleBack.removeLast();
        if (currentIndex >= 0) _shuffleUpcoming.insert(0, currentIndex);
        if (prevIdx >= 0 && prevIdx < queue.length) return prevIdx;
      }
      _ensureShuffleDeck();
      if (_shuffleUpcoming.isNotEmpty) return _shuffleUpcoming.removeLast();
    }
    return (currentIndex - 1 + queue.length) % queue.length;
  }

  String _urlCacheKey(SongItem song, int q) => '${song.hash}:$q';

  String? _readCachedUrl(SongItem song, int q) {
    final k = _urlCacheKey(song, q);
    final hit = _urlCache[k];
    if (hit == null) return null;
    if (DateTime.now().millisecondsSinceEpoch >= hit.expiresAtMs) {
      _urlCache.remove(k);
      return null;
    }
    return hit.url;
  }

  void _writeCachedUrl(SongItem song, int q, String url) {
    if (url.isEmpty) return;
    final k = _urlCacheKey(song, q);
    _urlCache.remove(k);
    _urlCache[k] = _CachedUrl(url, DateTime.now().millisecondsSinceEpoch + _urlCacheTtlMs);
    while (_urlCache.length > _maxUrlCache) {
      _urlCache.remove(_urlCache.keys.first);
    }
  }

  void _invalidateCachedUrl(SongItem song, int q) {
    _urlCache.remove(_urlCacheKey(song, q));
  }

  Future<String> _resolveSongUrl(SongItem song, int q, {bool bypassCache = false}) async {
    if (!bypassCache) {
      final cached = _readCachedUrl(song, q);
      if (cached != null) return cached;
    }
    final k = _urlCacheKey(song, q);
    if (!bypassCache && _urlInflight.containsKey(k)) {
      return _urlInflight[k]!;
    }
    final future = () async {
      try {
        final url = await api.fetchSongUrl(song, freePart: true, quality: q);
        if (url.isNotEmpty) {
          _writeCachedUrl(song, q, url);
          _clearUnavailable(song);
        }
        return url;
      } on SongUnavailableError {
        _markUnavailable(song);
        rethrow;
      } finally {
        _urlInflight.remove(k);
      }
    }();
    _urlInflight[k] = future;
    return future;
  }

  void _prefetchUpcoming() {
    final indices = _peekNextIndices(3);
    for (final idx in indices) {
      if (idx < 0 || idx >= queue.length) continue;
      final song = queue[idx];
      if (song.hash.isEmpty || isUnavailable(song)) continue;
      if (_readCachedUrl(song, quality) != null) continue;
      unawaited(
        _resolveSongUrl(song, quality).catchError((_) => ''),
      );
    }
  }

  Future<void> playQueue(List<SongItem> list, {int startIndex = 0}) async {
    if (list.isEmpty) return;
    queue = List<SongItem>.from(list);
    _resetShuffleDeck();
    final idx = startIndex.clamp(0, queue.length - 1);
    await _playIndex(idx, auto: false);
  }

  Future<void> playShuffled(List<SongItem> list) async {
    if (list.isEmpty) return;
    if (playMode != PlayMode.shuffle) {
      playMode = PlayMode.shuffle;
      await prefs.setString(_playModeKey, playMode.name);
      await audioHandler.setLoopOne(false);
    }
    queue = List<SongItem>.from(list);
    _resetShuffleDeck();
    final start = _rng.nextInt(queue.length);
    await _playIndex(start, auto: false);
  }

  Future<void> playSong(SongItem song, [List<SongItem>? contextList]) async {
    if (contextList != null && contextList.isNotEmpty) {
      final idx = contextList.indexWhere((s) => s.key == song.key);
      if (idx >= 0) {
        await playQueue(contextList, startIndex: idx);
        return;
      }
      await playQueue([song, ...contextList], startIndex: 0);
      return;
    }
    final existing = queue.indexWhere((s) => s.key == song.key);
    if (existing >= 0) {
      await _playIndex(existing, auto: false);
      return;
    }
    await playQueue([song], startIndex: 0);
  }

  Future<void> playAtIndex(int index) async {
    if (index < 0 || index >= queue.length) return;
    await _playIndex(index, auto: false);
  }

  Future<void> _handleTrackCompleted() async {
    if (queue.isEmpty) return;
    if (playMode == PlayMode.one) {
      await audioHandler.seek(Duration.zero);
      await audioHandler.play();
      return;
    }
    final nextIdx = _pickNextIndex(auto: true);
    if (nextIdx >= 0) {
      await _playIndex(nextIdx, auto: true);
    }
  }

  Future<void> _playIndex(
    int index, {
    required bool auto,
    Duration? initialPosition,
    int skippedCount = 0,
  }) async {
    if (index < 0 || index >= queue.length) return;
    final reqId = ++_requestId;

    currentIndex = index;
    final song = queue[index];
    error = '';
    loading = true;
    position = initialPosition ?? Duration.zero;
    duration = song.durationSeconds > 0 ? Duration(seconds: song.durationSeconds) : Duration.zero;
    notifyListeners();

    final token = audioHandler.beginTransition(_toMediaItem(song));

    try {
      final wasCached = _readCachedUrl(song, quality) != null;
      var url = '';
      try {
        url = await _resolveSongUrl(song, quality);
      } on SongUnavailableError {
        rethrow;
      } catch (firstErr) {
        if (reqId != _requestId) return;
        // 自动切歌时遇到短暂网络波动重试一次
        if (auto) {
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          if (reqId != _requestId) return;
          url = await _resolveSongUrl(song, quality, bypassCache: true);
        } else {
          rethrow;
        }
      }

      if (reqId != _requestId) return;
      if (url.isEmpty) {
        throw Exception('这首歌暂时无法播放（可能需会员或无版权）');
      }

      var candidates = api.buildAudioCandidates(url);
      try {
        final started = await audioHandler.playFromCandidates(
          candidates,
          token: token,
          initialPosition: initialPosition,
          autoPlay: true,
        );
        if (!started || reqId != _requestId) return;
      } catch (playErr) {
        if (reqId != _requestId) return;
        // 如果使用的是缓存 URL 失效，清空缓存重新拉取一次
        if (wasCached) {
          _invalidateCachedUrl(song, quality);
          final freshUrl = await _resolveSongUrl(song, quality, bypassCache: true);
          if (reqId != _requestId) return;
          if (freshUrl.isEmpty) rethrow;
          candidates = api.buildAudioCandidates(freshUrl);
          final started = await audioHandler.playFromCandidates(
            candidates,
            token: token,
            initialPosition: initialPosition,
            autoPlay: true,
          );
          if (!started || reqId != _requestId) return;
        } else {
          rethrow;
        }
      }

      _recordPlayed(song);
      error = '';
      loading = false;
      playing = true;
      notifyListeners();
      _prefetchUpcoming();
    } on SongUnavailableError catch (e) {
      if (reqId != _requestId) return;
      _markUnavailable(song);
      if (auto && queue.length > 1 && skippedCount < queue.length - 1) {
        final nextIdx = _pickNextIndex(auto: true);
        if (nextIdx >= 0 && nextIdx != index) {
          await _playIndex(nextIdx, auto: true, skippedCount: skippedCount + 1);
          return;
        }
      }
      audioHandler.abortTransition(token);
      loading = false;
      playing = false;
      error = e.message;
      notifyListeners();
    } catch (e) {
      if (reqId != _requestId) return;
      // 自动切歌遇到单曲播放错误时最多跳过 3 首，避免蓝牙熄屏卡死
      if (auto && queue.length > 1 && skippedCount < 3) {
        final nextIdx = _pickNextIndex(auto: true);
        if (nextIdx >= 0 && nextIdx != index) {
          await _playIndex(nextIdx, auto: true, skippedCount: skippedCount + 1);
          return;
        }
      }
      audioHandler.abortTransition(token);
      loading = false;
      playing = false;
      error = e.toString().replaceFirst('Exception: ', '');
      if (error.isEmpty) error = '播放失败，请稍后重试';
      notifyListeners();
    }
  }

  Future<void> toggle() async {
    if (currentSong == null) return;
    if (playing) {
      await audioHandler.pause();
    } else if (audioHandler.player.audioSource != null) {
      await audioHandler.play();
    } else {
      await _playIndex(currentIndex, auto: false);
    }
  }

  Future<void> pause() async {
    if (playing) {
      await audioHandler.pause();
    }
  }

  Future<void> seek(Duration target) async {
    if (duration <= Duration.zero) return;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > duration ? duration : target);
    position = clamped;
    notifyListeners();
    await audioHandler.seek(clamped);
  }

  Future<void> next() async {
    if (queue.isEmpty) return;
    final idx = _pickNextIndex(auto: false);
    if (idx >= 0) {
      await _playIndex(idx, auto: false);
    }
  }

  Future<void> prev() async {
    if (queue.isEmpty) return;
    if (position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    final idx = _pickPrevIndex();
    if (idx >= 0) {
      await _playIndex(idx, auto: false);
    }
  }

  Future<void> setQuality(int nextQuality) async {
    if (nextQuality != 128 && nextQuality != 320) return;
    if (quality == nextQuality) return;
    quality = nextQuality;
    await prefs.setInt(_qualityKey, quality);
    notifyListeners();
    if (currentSong != null && currentIndex >= 0) {
      final resumeAt = position;
      await _playIndex(currentIndex, auto: false, initialPosition: resumeAt);
    }
  }

  Future<void> cyclePlayMode() async {
    switch (playMode) {
      case PlayMode.order:
        playMode = PlayMode.shuffle;
        _resetShuffleDeck();
        break;
      case PlayMode.shuffle:
        playMode = PlayMode.one;
        break;
      case PlayMode.one:
        playMode = PlayMode.order;
        break;
    }
    await prefs.setString(_playModeKey, playMode.name);
    await audioHandler.setLoopOne(playMode == PlayMode.one);
    notifyListeners();
    _prefetchUpcoming();
  }

  Future<void> stopAndReset() async {
    _requestId++;
    await audioHandler.stopAndClear();
    queue = [];
    currentIndex = -1;
    playing = false;
    loading = false;
    error = '';
    position = Duration.zero;
    duration = Duration.zero;
    _resetShuffleDeck();
    notifyListeners();
  }

  List<LyricLine>? getCachedLyrics(SongItem song) => _lyricCache[song.key];

  Future<List<LyricLine>> loadLyrics(SongItem song) async {
    final k = song.key;
    final cached = _lyricCache[k];
    if (cached != null) return cached;
    if (_lyricInflight.containsKey(k)) return _lyricInflight[k]!;

    final future = () async {
      try {
        final raw = await api.fetchLyricText(song);
        final parsed = parseLyric(raw);
        _lyricCache.remove(k);
        _lyricCache[k] = parsed;
        while (_lyricCache.length > _maxLyricCache) {
          _lyricCache.remove(_lyricCache.keys.first);
        }
        return parsed;
      } catch (_) {
        return const <LyricLine>[];
      } finally {
        _lyricInflight.remove(k);
      }
    }();
    _lyricInflight[k] = future;
    return future;
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    super.dispose();
  }
}
