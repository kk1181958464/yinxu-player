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
  const PlaylistScreen({super.key, required this.playlist});

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  List<SongItem> _songs = const [];
  bool _loading = true;
  String _error = '';
  String _deleteError = '';
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _loadTracks();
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

    return Stack(
      children: [
        // 顶部 280px 弥散封面氛围光（.page-ambient）
        if (ambientUrl.isNotEmpty && !_loading)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 280,
            child: IgnorePointer(
              child: ClipRect(
                child: ShaderMask(
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.46, 1.0],
                    colors: [
                      Color(0xEBFFFFFF),
                      Color(0x7AFFFFFF),
                      Color(0x00FFFFFF),
                    ],
                  ).createShader(bounds),
                  blendMode: BlendMode.dstIn,
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 52, sigmaY: 52),
                    child: Opacity(
                      opacity: 0.52,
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
          ),

        RefreshIndicator(
          color: AppColors.accent,
          backgroundColor: AppColors.surface2,
          onRefresh: _loadTracks,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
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
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x8C000000),
                              blurRadius: 48,
                              offset: Offset(0, 20),
                            ),
                          ],
                        ),
                        child: CoverArt(
                          url: heroCover,
                          size: 112,
                          radius: 8,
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
      ],
    );
  }
}
