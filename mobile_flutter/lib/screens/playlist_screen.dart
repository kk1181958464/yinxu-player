import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../providers/app_provider.dart';
import '../providers/player_provider.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/cover_art.dart';
import '../widgets/song_tile.dart';
import '../widgets/ui_primitives.dart';

class PlaylistScreen extends StatefulWidget {
  final PlaylistItem playlist;
  final VoidCallback? onBack;
  const PlaylistScreen({super.key, required this.playlist, this.onBack});

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _showCompactTitle = false;
  List<SongItem> _songs = const [];
  bool _loading = true;
  String _error = '';
  String _deleteError = '';
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadTracks();
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    final shouldShow = _scrollCtrl.hasClients && _scrollCtrl.offset > 116;
    if (shouldShow != _showCompactTitle && mounted) {
      setState(() => _showCompactTitle = shouldShow);
    }
  }

  @override
  void didUpdateWidget(covariant PlaylistScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlist.listid != widget.playlist.listid ||
        oldWidget.playlist.globalCollectionId != widget.playlist.globalCollectionId) {
      _loadTracks();
    }
  }

  Future<void> _loadTracks() async {
    setState(() {
      _loading = true;
      _error = '';
      _deleteError = '';
      _songs = const [];
    });
    final api = context.read<AppProvider>().api;
    try {
      final list = await api.fetchPlaylistTracks(
        listid: widget.playlist.listid.isNotEmpty ? widget.playlist.listid : null,
        globalCollectionId:
            widget.playlist.globalCollectionId.isNotEmpty ? widget.playlist.globalCollectionId : null,
        type: widget.playlist.type,
        page: 1,
        pagesize: 300,
      );
      if (!mounted) return;
      final sorted = List<SongItem>.from(list)
        ..sort((a, b) {
          if (a.collecttime != b.collecttime) {
            return b.collecttime.compareTo(a.collecttime);
          }
          return b.publishDate.compareTo(a.publishDate);
        });
      setState(() {
        _songs = sorted;
        _loading = false;
      });
      api.fillMissingCovers(sorted).then((_) {
        if (mounted) setState(() {});
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _removeSong(SongItem song) async {
    if (_deleting) return;
    if (widget.playlist.listid.isEmpty) {
      setState(() => _deleteError = '只有自己的歌单才能删除歌曲');
      return;
    }
    if (song.fileid <= 0) {
      setState(() => _deleteError = '这首歌缺少文件 ID，暂时无法删除');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.dialogBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        title: const Text('删除歌曲', style: TextStyle(color: AppColors.text, fontSize: 16)),
        content: Text(
          '从歌单删除《${song.title}》？',
          style: const TextStyle(color: AppColors.text2, fontSize: 13),
        ),
        actions: [
          AppButton(
            label: '取消',
            variant: AppBtnVariant.ghost,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          AppButton(
            label: '删除',
            variant: AppBtnVariant.primary,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() {
      _deleting = true;
      _deleteError = '';
    });
    final app = context.read<AppProvider>();
    try {
      await app.api.removePlaylistTracks(widget.playlist.listid, song.fileid);
      if (!mounted) return;
      setState(() {
        _songs = _songs.where((s) => s.fileid != song.fileid).toList();
      });
      app.loadPlaylists();
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleteError = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerProvider>();
    final totalSec = _songs.fold<int>(0, (sum, s) => sum + s.durationSeconds);
    final heroCover = widget.playlist.cover.isNotEmpty
        ? widget.playlist.cover
        : (_songs.isNotEmpty ? _songs.first.cover : '');
    final ambientUrl = heroCover.isNotEmpty ? coverAtSize(heroCover, 640) : '';
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 18;

    return Stack(
      children: [
        // 顶部通顶弥散封面氛围光（向上延伸到系统状态栏背后）
        if (ambientUrl.isNotEmpty && !_loading)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + 300,
            child: IgnorePointer(
              child: ClipRect(
                child: ShaderMask(
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.48, 1.0],
                    colors: [
                      Color(0xEBFFFFFF),
                      Color(0x7AFFFFFF),
                      Color(0x00FFFFFF),
                    ],
                  ).createShader(bounds),
                  blendMode: BlendMode.dstIn,
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 54, sigmaY: 54),
                    child: Opacity(
                      opacity: 0.56,
                      child: CachedNetworkImage(
                        imageUrl: ambientUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + 220,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.2, -1.05),
                    radius: 1.35,
                    colors: [
                      AppColors.accent.withValues(alpha: 0.08),
                      AppColors.accent.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),

        RefreshIndicator(
          color: AppColors.accent,
          backgroundColor: AppColors.surface2,
          edgeOffset: topInset + 48,
          onRefresh: _loadTracks,
          child: ListView(
            controller: _scrollCtrl,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(16, topInset + 54, 16, bottomPad),
            children: [
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 80),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.accent, strokeWidth: 2.3),
                  ),
                )
              else if (_error.isNotEmpty)
                StatePanel(
                  icon: Icons.error_outline_rounded,
                  title: '歌单加载失败',
                  description: _error,
                  action: AppButton(
                    label: '重试',
                    icon: const Icon(Icons.refresh_rounded, size: 15),
                    variant: AppBtnVariant.secondary,
                    onPressed: _loadTracks,
                  ),
                )
              else ...[
                // .playlist-hero
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 24,
                              offset: Offset(0, 10),
                            ),
                          ],
                        ),
                        child: CoverArt(
                          url: heroCover,
                          size: 112,
                          radius: 10,
                          imageSize: 360,
                          fallbackName: widget.playlist.name,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '歌单',
                              style: TextStyle(
                                color: AppColors.text2,
                                fontSize: 10,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.playlist.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.text,
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                height: 1.1,
                                letterSpacing: -0.7,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${_songs.length} 首${totalSec > 0 ? ' · ${formatDurationCn(totalSec)}' : ''}',
                              style: const TextStyle(
                                color: AppColors.text2,
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 9),
                            AppButton(
                              label: '播放',
                              icon: const Icon(Icons.play_arrow_rounded, size: 14),
                              variant: AppBtnVariant.primary,
                              height: 30,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              fontSize: 11.5,
                              onPressed: _songs.isEmpty
                                  ? null
                                  : () => player.playQueue(_songs, startIndex: 0),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                if (_deleteError.isNotEmpty) ...[
                  FormErrorBanner(message: _deleteError),
                  const SizedBox(height: 12),
                ],

                if (_songs.isEmpty)
                  const StatePanel(
                    description: '这个歌单还没有歌曲',
                    compact: true,
                  )
                else ...[
                  const SongListHeader(hasAction: true),
                  const SizedBox(height: 2),
                  ...List.generate(
                    _songs.length,
                    (i) => SongTile(
                      song: _songs[i],
                      contextQueue: _songs,
                      indexNumber: i + 1,
                      onDelete: () => _removeSong(_songs[i]),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),

        // 顶部轻量悬浮返回键 + 向下滚动后才平滑浮现的紧凑歌单名（平时绝不重复标题）
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _showCompactTitle ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                const Color(0xFF0F0F13).withValues(alpha: 0.92),
                                const Color(0xFF0F0F13).withValues(alpha: 0.72),
                                const Color(0xFF0F0F13).withValues(alpha: 0.0),
                              ],
                              stops: const [0.0, 0.75, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(14, topInset + 8, 16, 12),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: widget.onBack,
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.09),
                            width: 0.6,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.chevron_left_rounded,
                          color: AppColors.text,
                          size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AnimatedOpacity(
                        opacity: _showCompactTitle ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: Text(
                          widget.playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.text,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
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
    );
  }
}
