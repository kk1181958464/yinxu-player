import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/song.dart';
import '../providers/app_provider.dart';
import '../providers/player_provider.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/cover_art.dart';
import '../widgets/song_tile.dart';
import '../widgets/ui_primitives.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onOpenProfile;
  const HomeScreen({super.key, this.onOpenProfile});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const int _pageSize = 20;

  List<SongItem> _songs = const [];
  List<SongItem> _featured = const [];
  int _page = 1;
  int _total = 0;
  bool _loading = true;
  bool _pageLoading = false;
  String _error = '';
  String _pageError = '';

  int get _pageCount => _total > 0 ? (_total / _pageSize).ceil().clamp(1, 9999) : 1;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = '';
      _pageError = '';
      _page = 1;
      _total = 0;
    });
    final api = context.read<AppProvider>().api;
    try {
      final res = await api.fetchTopSongsPage(page: 1, pagesize: _pageSize);
      if (!mounted) return;
      setState(() {
        _songs = res.songs;
        _featured = res.songs;
        _page = res.page;
        _total = res.total;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _songs = const [];
        _featured = const [];
        _loading = false;
      });
    }
  }

  Future<void> _goToPage(int target) async {
    if (_loading || _pageLoading) return;
    final nextPage = target.clamp(1, _pageCount);
    if (nextPage == _page) return;
    setState(() {
      _pageLoading = true;
      _pageError = '';
    });
    final api = context.read<AppProvider>().api;
    try {
      final res = await api.fetchTopSongsPage(page: nextPage, pagesize: _pageSize);
      if (!mounted) return;
      setState(() {
        _songs = res.songs;
        _page = res.page;
        _total = res.total;
        _pageLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pageError = e.toString().replaceFirst('Exception: ', '');
        _pageLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final player = context.read<PlayerProvider>();
    final hero = _featured.isNotEmpty ? _featured.first : null;
    final shelf = _featured.take(6).toList();
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 18;

    return RefreshIndicator(
      color: AppColors.accent,
      backgroundColor: AppColors.surface2,
      edgeOffset: topInset,
      onRefresh: _loadInitial,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset + 14, 16, bottomPad),
        children: [
          // 原生 Apple Music 风格大标题头：右侧融入轻量圆形头像，去掉独立顶栏
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Expanded(
                child: Text(
                  '现在就听',
                  style: TextStyle(
                    color: AppColors.text,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                    letterSpacing: -0.7,
                  ),
                ),
              ),
              GestureDetector(
                onTap: widget.onOpenProfile,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                      width: 0.8,
                    ),
                  ),
                  child: CoverArt(
                    url: app.userPic,
                    size: 32,
                    circular: true,
                    imageSize: 120,
                    fallbackName: app.displayName,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${greeting()}，${app.displayName}。为你准备了今天的新鲜音乐。',
            style: const TextStyle(
              color: AppColors.text2,
              fontSize: 12.5,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 18),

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
              title: '推荐加载失败',
              description: _error,
              action: AppButton(
                label: '重新加载',
                icon: const Icon(Icons.refresh_rounded, size: 15),
                variant: AppBtnVariant.secondary,
                onPressed: _loadInitial,
              ),
            )
          else if (hero == null)
            StatePanel(
              title: '暂时没有推荐',
              description: '稍后再来看看，或直接去搜索喜欢的歌曲。',
              action: AppButton(
                label: '重新加载',
                variant: AppBtnVariant.secondary,
                onPressed: _loadInitial,
              ),
            )
          else ...[
            // 今日精选 Hero 卡（.hero）
            _HeroPickCard(
              song: hero,
              totalCount: _songs.length,
              onPlayHero: () => player.playSong(hero, _featured),
              onPlayAll: () => player.playQueue(_songs, startIndex: 0),
            ),

            // 新歌速递（.section + .shelf）
            const SizedBox(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                const Text(
                  '新歌速递',
                  style: TextStyle(
                    color: AppColors.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => player.playQueue(_songs, startIndex: 0),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                    child: Text(
                      '播放全部',
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 180,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: shelf.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  final s = shelf[i];
                  return MediaCardTile(
                    title: s.title,
                    subtitle: s.artist,
                    cover: s.cover,
                    size: 132,
                    onTap: () => player.playSong(s, _featured),
                  );
                },
              ),
            ),

            // 全部新歌（.section + SongList）
            const SizedBox(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                const Text(
                  '全部新歌',
                  style: TextStyle(
                    color: AppColors.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                  ),
                ),
                const Spacer(),
                Text(
                  _total > 0 ? '共 $_total 首' : '${_songs.length} 首',
                  style: const TextStyle(
                    color: AppColors.text3,
                    fontSize: 11,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const SongListHeader(),
            const SizedBox(height: 2),
            ...List.generate(
              _songs.length,
              (i) => SongTile(
                song: _songs[i],
                contextQueue: _songs,
                indexNumber: i + 1,
              ),
            ),

            if (_songs.isNotEmpty && _total > _pageSize) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppButton(
                    label: '上一页',
                    variant: AppBtnVariant.secondary,
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    fontSize: 12,
                    onPressed: (_page > 1 && !_pageLoading) ? () => _goToPage(_page - 1) : null,
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 84,
                    child: Text(
                      _pageLoading ? '加载中…' : '第 $_page / $_pageCount 页',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.text3,
                        fontSize: 11.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  AppButton(
                    label: '下一页',
                    variant: AppBtnVariant.secondary,
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    fontSize: 12,
                    onPressed:
                        (_page < _pageCount && !_pageLoading) ? () => _goToPage(_page + 1) : null,
                  ),
                ],
              ),
            ],
            if (_pageError.isNotEmpty) ...[
              const SizedBox(height: 12),
              FormErrorBanner(message: _pageError),
            ],
          ],
        ],
      ),
    );
  }
}

class _HeroPickCard extends StatelessWidget {
  final SongItem song;
  final int totalCount;
  final VoidCallback onPlayHero;
  final VoidCallback onPlayAll;

  const _HeroPickCard({
    required this.song,
    required this.totalCount,
    required this.onPlayHero,
    required this.onPlayAll,
  });

  @override
  Widget build(BuildContext context) {
    final bgUrl = song.cover.isNotEmpty ? coverAtSize(song.cover, 480) : '';
    final sub = song.album.isNotEmpty ? '${song.artist} · ${song.album}' : song.artist;

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Stack(
        children: [
          Positioned.fill(
            child: bgUrl.isNotEmpty
                ? ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 38, sigmaY: 38),
                    child: CachedNetworkImage(
                      imageUrl: bgUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => Container(color: AppColors.surface2),
                    ),
                  )
                : Container(color: AppColors.surface2),
          ),
          // .hero::after 渐变遮罩
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  stops: const [0.0, 0.55, 1.0],
                  colors: [
                    const Color(0xFF08080A).withValues(alpha: 0.9),
                    const Color(0xFF08080A).withValues(alpha: 0.52),
                    const Color(0xFF08080A).withValues(alpha: 0.76),
                  ],
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 22,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: CoverArt(
                    url: song.cover,
                    size: 104,
                    radius: 10,
                    imageSize: 320,
                    fallbackName: song.title,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '今日精选',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          height: 1.16,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.66),
                          fontSize: 11.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          AppButton(
                            label: '播放',
                            icon: const Icon(Icons.play_arrow_rounded, size: 14),
                            variant: AppBtnVariant.primary,
                            height: 30,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            fontSize: 11.5,
                            onPressed: onPlayHero,
                          ),
                          AppButton(
                            label: '播放全部 $totalCount 首',
                            variant: AppBtnVariant.glass,
                            height: 30,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            fontSize: 11.5,
                            onPressed: onPlayAll,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
