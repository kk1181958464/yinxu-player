import 'dart:math' as math;
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/lyric_line.dart';
import '../models/song.dart';
import '../providers/player_provider.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'cover_art.dart';

Future<void> showFullPlayerSheet(BuildContext context) async {
  await Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 360),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, _, _) => const _FullPlayerSheet(),
      transitionsBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: const Cubic(0.32, 0.72, 0, 1),
          reverseCurve: const Cubic(0.4, 0, 1, 1),
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    ),
  );
}

class _FullPlayerSheet extends StatefulWidget {
  const _FullPlayerSheet();

  @override
  State<_FullPlayerSheet> createState() => _FullPlayerSheetState();
}

class _FullPlayerSheetState extends State<_FullPlayerSheet> {
  bool _showLyrics = false;
  double? _dragFraction;

  String _loadedSongKey = '';
  bool _lyricLoading = false;
  List<LyricLine> _lyrics = const [];
  List<GlobalKey> _lineKeys = const [];
  int _lastScrolledLine = -1;
  bool _needsInstantLyricSnap = true;
  DateTime _userScrollPauseUntil = DateTime.fromMillisecondsSinceEpoch(0);
  final ScrollController _lyricScroll = ScrollController();

  @override
  void dispose() {
    _lyricScroll.dispose();
    super.dispose();
  }

  void _ensureLyricsLoaded(PlayerProvider player, SongItem song) {
    if (_loadedSongKey == song.key) return;
    _loadedSongKey = song.key;
    _lastScrolledLine = -1;
    _needsInstantLyricSnap = true;

    final cached = player.getCachedLyrics(song);
    if (cached != null) {
      _lyrics = cached;
      _lineKeys = List.generate(cached.length, (_) => GlobalKey());
      _lyricLoading = false;
      return;
    }

    _lyrics = const [];
    _lineKeys = const [];
    _lyricLoading = true;
    final targetKey = song.key;
    player.loadLyrics(song).then((lines) {
      if (!mounted || _loadedSongKey != targetKey) return;
      setState(() {
        _lyrics = lines;
        _lineKeys = List.generate(lines.length, (_) => GlobalKey());
        _lyricLoading = false;
        _lastScrolledLine = -1;
        _needsInstantLyricSnap = true;
      });
    });
  }

  int _activeLyricIndex(double seconds) {
    if (_lyrics.isEmpty) return -1;
    final now = seconds + 0.25;
    var index = -1;
    for (var i = 0; i < _lyrics.length; i++) {
      if (_lyrics[i].time <= now) {
        index = i;
      } else {
        break;
      }
    }
    return index;
  }

  void _maybeScrollToLine(int idx) {
    if (!_showLyrics || idx < 0 || idx == _lastScrolledLine || idx >= _lineKeys.length) {
      return;
    }
    if (!_needsInstantLyricSnap && DateTime.now().isBefore(_userScrollPauseUntil)) {
      return;
    }
    final instant = _needsInstantLyricSnap;
    _lastScrolledLine = idx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || idx >= _lineKeys.length) return;
      final ctx = _lineKeys[idx].currentContext;
      if (ctx != null) {
        _needsInstantLyricSnap = false;
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.45,
          duration: instant ? Duration.zero : const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  IconData _modeIcon(PlayMode mode) {
    switch (mode) {
      case PlayMode.order:
        return Icons.repeat_rounded;
      case PlayMode.shuffle:
        return Icons.shuffle_rounded;
      case PlayMode.one:
        return Icons.repeat_one_rounded;
    }
  }

  void _openQueue(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.queueBg,
      barrierColor: Colors.black.withValues(alpha: 0.56),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => const _MobileQueueSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final song = player.currentSong;
    if (song == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
      return const SizedBox.shrink();
    }

    _ensureLyricsLoaded(player, song);

    final durSec = player.duration.inMilliseconds / 1000.0;
    final posSec = player.position.inMilliseconds / 1000.0;
    final liveFraction = durSec > 0 ? (posSec / durSec).clamp(0.0, 1.0) : 0.0;
    final sliderValue = _dragFraction ?? liveFraction;
    final displayPosSec = _dragFraction != null ? _dragFraction! * durSec : posSec;
    final activeLine = _activeLyricIndex(displayPosSec);
    if (_showLyrics) _maybeScrollToLine(activeLine);

    final media = MediaQuery.of(context);
    final mediaSize = media.size;
    final topInset = math.max(media.padding.top, media.viewPadding.top);
    final bottomInset = math.max(media.padding.bottom, media.viewPadding.bottom);
    final artSize = math.min(mediaSize.width * 0.62, 260.0);
    final ambientCover = song.cover.isNotEmpty ? coverAtSize(song.cover, 480) : '';

    return Scaffold(
      backgroundColor: AppColors.bgShell,
      body: Container(
        // 与 PC 端统一的深邃黑曜石底座 + 封面弥散氛围光
        color: AppColors.bgShell,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 柔和封面氛围光（与 PC 端 .now-page-glow 呼应）
            if (ambientCover.isNotEmpty)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: mediaSize.height * 0.68,
                child: IgnorePointer(
                  child: ClipRect(
                    child: ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.52, 1.0],
                        colors: [
                          Color(0xD9FFFFFF),
                          Color(0x55FFFFFF),
                          Color(0x00FFFFFF),
                        ],
                      ).createShader(bounds),
                      blendMode: BlendMode.dstIn,
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 64, sigmaY: 64),
                        child: Opacity(
                          opacity: 0.22,
                          child: CachedNetworkImage(
                            imageUrl: ambientCover,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // 顶部极轻微光兜底（无封面时同样通透）
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: mediaSize.height * 0.5,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.topCenter,
                      radius: 1.05,
                      colors: [
                        const Color(0xFF25252F).withValues(alpha: 0.45),
                        const Color(0x0025252F),
                      ],
                      stops: const [0.0, 0.68],
                    ),
                  ),
                ),
              ),
            ),

            Padding(
              padding: EdgeInsets.fromLTRB(22, topInset + 12, 22, bottomInset + 22),
              child: Column(
                  children: [
                    // 顶部栏：左侧「正在播放」，右侧「高品/标准」胶囊 + 下拉收起
                    Row(
                      children: [
                        const Text(
                          '正在播放',
                          style: TextStyle(color: AppColors.text3, fontSize: 11.5),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () =>
                              player.setQuality(player.quality == 320 ? 128 : 320),
                          child: Container(
                            height: 24,
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: player.quality == 320
                                  ? AppColors.accentSoft
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: player.quality == 320
                                    ? AppColors.accent.withValues(alpha: 0.35)
                                    : AppColors.hairline,
                              ),
                            ),
                            child: Text(
                              player.quality == 320 ? '高品' : '标准',
                              style: TextStyle(
                                color: player.quality == 320
                                    ? AppColors.accent
                                    : AppColors.text3,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          behavior: HitTestBehavior.opaque,
                          child: const SizedBox(
                            width: 38,
                            height: 38,
                            child: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: AppColors.text2,
                              size: 24,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    // 中央舞台：封面视图 <-> 歌词视图
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: _showLyrics
                            ? _buildLyricsView(player, activeLine)
                            : _buildCoverView(song, player, artSize),
                      ),
                    ),

                    // 进度条
                    const SizedBox(height: 16),
                    SliderTheme(
                      data: SliderThemeData(
                        trackHeight: 4,
                        activeTrackColor: AppColors.accent,
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                        thumbColor: Colors.white,
                        overlayColor: Colors.white.withValues(alpha: 0.12),
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                        trackShape: const _EdgeToEdgeTrackShape(),
                      ),
                      child: SizedBox(
                        height: 22,
                        child: Slider(
                          value: sliderValue.clamp(0.0, 1.0),
                          onChanged: durSec > 0
                              ? (v) => setState(() => _dragFraction = v)
                              : null,
                          onChangeEnd: durSec > 0
                              ? (v) {
                                  setState(() => _dragFraction = null);
                                  player.seek(
                                    Duration(milliseconds: (v * durSec * 1000).round()),
                                  );
                                }
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          formatClock(displayPosSec),
                          style: const TextStyle(
                            color: AppColors.text3,
                            fontSize: 11,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          formatClock(durSec),
                          style: const TextStyle(
                            color: AppColors.text3,
                            fontSize: 11,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    // 底部 5 键控制栏（与 mobile.css .player-sheet-controls 1:1）
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          GestureDetector(
                            onTap: () => player.cyclePlayMode(),
                            behavior: HitTestBehavior.opaque,
                            child: SizedBox(
                              width: 38,
                              height: 38,
                              child: Icon(
                                _modeIcon(player.playMode),
                                size: 20,
                                color: player.playMode == PlayMode.order
                                    ? AppColors.text2
                                    : AppColors.accent,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: player.queue.isNotEmpty ? () => player.prev() : null,
                            behavior: HitTestBehavior.opaque,
                            child: const SizedBox(
                              width: 42,
                              height: 42,
                              child: Icon(
                                Icons.skip_previous_rounded,
                                color: AppColors.text,
                                size: 30,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => player.toggle(),
                            child: Container(
                              width: 56,
                              height: 56,
                              decoration: const BoxDecoration(
                                color: AppColors.text,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: player.loading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.3,
                                        color: Color(0xFF111111),
                                      ),
                                    )
                                  : Icon(
                                      player.playing
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      color: const Color(0xFF111111),
                                      size: 28,
                                    ),
                            ),
                          ),
                          GestureDetector(
                            onTap: player.queue.isNotEmpty ? () => player.next() : null,
                            behavior: HitTestBehavior.opaque,
                            child: const SizedBox(
                              width: 42,
                              height: 42,
                              child: Icon(
                                Icons.skip_next_rounded,
                                color: AppColors.text,
                                size: 30,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _openQueue(context),
                            behavior: HitTestBehavior.opaque,
                            child: const SizedBox(
                              width: 38,
                              height: 38,
                              child: Icon(
                                Icons.queue_music_rounded,
                                size: 22,
                                color: AppColors.text2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverView(SongItem song, PlayerProvider player, double artSize) {
    return GestureDetector(
      key: const ValueKey('sheet_cover'),
      onTap: () {
        setState(() {
          _showLyrics = true;
          _lastScrolledLine = -1;
          _needsInstantLyricSnap = true;
        });
      },
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: artSize,
            height: artSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x8C000000),
                  blurRadius: 70,
                  offset: Offset(0, 26),
                ),
              ],
            ),
            child: CoverArt(
              url: song.cover,
              size: artSize,
              radius: 18,
              imageSize: 480,
              fallbackName: song.title,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            song.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.text,
              fontSize: 21,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            song.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.text2,
              fontSize: 13,
            ),
          ),
          if (player.error.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              player.error,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.errorText,
                fontSize: 11.5,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 14),
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Aa',
                style: TextStyle(
                  color: AppColors.text3,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(width: 5),
              Text(
                '轻点封面查看歌词',
                style: TextStyle(color: AppColors.text3, fontSize: 10.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsView(PlayerProvider player, int activeLine) {
    return GestureDetector(
      key: const ValueKey('sheet_lyrics'),
      onTap: () => setState(() => _showLyrics = false),
      behavior: HitTestBehavior.opaque,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '歌词',
                  style: TextStyle(color: AppColors.text2, fontSize: 11.5),
                ),
                GestureDetector(
                  onTap: () => setState(() => _showLyrics = false),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.image_outlined, size: 13, color: AppColors.text3),
                        SizedBox(width: 4),
                        Text(
                          '封面',
                          style: TextStyle(color: AppColors.text3, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _lyricLoading
                ? const Center(
                    child: Text(
                      '歌词加载中…',
                      style: TextStyle(color: AppColors.text3, fontSize: 12),
                    ),
                  )
                : _lyrics.isEmpty
                    ? const Center(
                        child: Text(
                          '暂无歌词',
                          style: TextStyle(color: AppColors.text3, fontSize: 12),
                        ),
                      )
                    : NotificationListener<UserScrollNotification>(
                        onNotification: (_) {
                          _userScrollPauseUntil =
                              DateTime.now().add(const Duration(seconds: 4));
                          return false;
                        },
                        child: ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.white,
                              Colors.white,
                              Colors.transparent,
                            ],
                            stops: [0.0, 0.12, 0.88, 1.0],
                          ).createShader(bounds),
                          blendMode: BlendMode.dstIn,
                          child: SingleChildScrollView(
                            controller: _lyricScroll,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 40,
                            ),
                            child: Column(
                              children: List.generate(_lyrics.length, (i) {
                                final line = _lyrics[i];
                                final isActive = i == activeLine;
                                return GestureDetector(
                                  key: _lineKeys[i],
                                  onTap: () {
                                    _userScrollPauseUntil =
                                        DateTime.fromMillisecondsSinceEpoch(0);
                                    player.seek(
                                      Duration(
                                        milliseconds: (line.time * 1000).round(),
                                      ),
                                    );
                                  },
                                  behavior: HitTestBehavior.opaque,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 5),
                                    child: AnimatedScale(
                                      scale: isActive ? 1.0 : 0.8125,
                                      duration: const Duration(milliseconds: 300),
                                      curve: Curves.easeOutCubic,
                                      child: AnimatedDefaultTextStyle(
                                        duration: const Duration(milliseconds: 220),
                                        style: (Theme.of(context).textTheme.bodyMedium ??
                                                const TextStyle())
                                            .copyWith(
                                              color: isActive
                                                  ? AppColors.text
                                                  : AppColors.text3,
                                              fontSize: 16,
                                              fontWeight: isActive
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                              height: 1.5,
                                            ),
                                        child: Text(
                                          line.text,
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _EdgeToEdgeTrackShape extends RoundedRectSliderTrackShape {
  const _EdgeToEdgeTrackShape();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 4;
    final trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    return Rect.fromLTWH(offset.dx, trackTop, parentBox.size.width, trackHeight);
  }
}

class _MobileQueueSheet extends StatelessWidget {
  const _MobileQueueSheet();

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 12),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.hairline)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '播放列表',
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${player.queue.length} 首',
                          style: const TextStyle(
                            color: AppColors.text3,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    behavior: HitTestBehavior.opaque,
                    child: const SizedBox(
                      width: 32,
                      height: 32,
                      child: Icon(Icons.close_rounded, color: AppColors.text2, size: 20),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                itemCount: player.queue.length,
                itemBuilder: (_, idx) {
                  final item = player.queue[idx];
                  final active = idx == player.currentIndex;
                  return Material(
                    color: active ? AppColors.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      onTap: () {
                        Navigator.of(context).pop();
                        player.playAtIndex(idx);
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        child: Row(
                          children: [
                            CoverArt(
                              url: item.cover,
                              size: 38,
                              radius: 5,
                              fallbackName: item.title,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.text,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.text2,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (active)
                              const Text(
                                '播放中',
                                style: TextStyle(
                                  color: AppColors.accent,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
