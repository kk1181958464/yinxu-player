import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/playlist.dart';
import '../providers/app_provider.dart';
import '../providers/update_provider.dart';
import '../providers/vip_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/cover_art.dart';
import '../widgets/ui_primitives.dart';
import '../widgets/update_dialog.dart';

class LibraryScreen extends StatelessWidget {
  final ValueChanged<PlaylistItem> onOpenPlaylist;
  final VoidCallback onOpenVip;

  const LibraryScreen({
    super.key,
    required this.onOpenPlaylist,
    required this.onOpenVip,
  });

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final vip = context.watch<VipProvider>();
    final upd = context.watch<UpdateProvider>();
    final activeVips = vip.products.where((p) => p.active).toList();
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 18;

    return RefreshIndicator(
      color: AppColors.accent,
      backgroundColor: AppColors.surface2,
      edgeOffset: topInset,
      onRefresh: () async {
        await Future.wait([app.loadPlaylists(), vip.refreshVip()]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset + 14, 16, bottomPad),
        children: [
          // 开放式头部 + 柔和底部分隔
          Container(
            padding: const EdgeInsets.only(top: 2, bottom: 20),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Colors.white.withValues(alpha: 0.055)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x59000000),
                            blurRadius: 24,
                            offset: Offset(0, 10),
                          ),
                        ],
                      ),
                      child: CoverArt(
                        url: app.userPic,
                        size: 64,
                        circular: true,
                        fallbackName: app.displayName,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            app.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.text,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                              letterSpacing: -0.6,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (app.userid.isNotEmpty)
                                Text(
                                  'UID ${app.userid}',
                                  style: const TextStyle(
                                    color: AppColors.text3,
                                    fontSize: 12,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              _metaPill('已登录'),
                              ...activeVips.map((p) => _metaPill(p.label)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AppButton(
                      label: app.playlistsLoading ? '同步中' : '刷新歌单',
                      icon: const Icon(Icons.refresh_rounded, size: 15),
                      variant: AppBtnVariant.secondary,
                      onPressed: app.playlistsLoading ? null : () => app.loadPlaylists(),
                    ),
                    AppButton(
                      label: '会员',
                      icon: const Icon(Icons.workspace_premium_outlined, size: 15),
                      variant: AppBtnVariant.ghost,
                      onPressed: onOpenVip,
                    ),
                    AppButton(
                      label: '检查更新',
                      icon: const Icon(Icons.download_rounded, size: 15),
                      variant: AppBtnVariant.ghost,
                      showDot: upd.hasUpdate,
                      onPressed: () => showUpdateDialog(context),
                    ),
                    AppButton(
                      label: '退出登录',
                      icon: const Icon(Icons.logout_rounded, size: 15),
                      variant: AppBtnVariant.ghost,
                      onPressed: () => app.logout(),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // 我的歌单标题
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              const Text(
                '我的歌单',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '${app.playlists.length} 个',
                style: const TextStyle(color: AppColors.text3, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (app.playlistsLoading && app.playlists.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 50),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.accent, strokeWidth: 2.3),
              ),
            )
          else if (app.playlistsError.isNotEmpty)
            StatePanel(
              icon: Icons.error_outline_rounded,
              title: app.authExpired ? '登录已过期' : '歌单同步失败',
              description: app.playlistsError,
              action: AppButton(
                label: app.authExpired ? '重新登录' : '重试',
                icon: const Icon(Icons.refresh_rounded, size: 15),
                variant: AppBtnVariant.secondary,
                onPressed: app.authExpired ? () => app.logout() : () => app.loadPlaylists(),
              ),
            )
          else if (app.playlists.isEmpty)
            StatePanel(
              icon: Icons.queue_music_rounded,
              title: '还没有歌单',
              description: '在手机音乐 App 中创建或收藏歌单后，这里会自动同步。',
              action: AppButton(
                label: '刷新',
                icon: const Icon(Icons.refresh_rounded, size: 15),
                variant: AppBtnVariant.secondary,
                onPressed: () => app.loadPlaylists(),
              ),
            )
          else
            LayoutBuilder(
              builder: (_, constraints) {
                final cardSize = (constraints.maxWidth - 12) / 2;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 18,
                    mainAxisExtent: cardSize + 46,
                  ),
                  itemCount: app.playlists.length,
                  itemBuilder: (_, idx) {
                    final pl = app.playlists[idx];
                    return MediaCardTile(
                      title: pl.name,
                      subtitle: '${pl.count} 首歌曲',
                      cover: pl.cover,
                      size: cardSize,
                      onTap: () => onOpenPlaylist(pl),
                    );
                  },
                );
              },
            ),

          // 关于与免责声明（.legal）
          Container(
            margin: const EdgeInsets.only(top: 30),
            padding: const EdgeInsets.only(top: 16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.hairline)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '关于与免责声明',
                  style: TextStyle(
                    color: AppColors.text2,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  '本项目是第三方非官方音乐客户端，接口来自开源音乐接口，仅供学习与研究使用。音乐版权归权利人所有，请遵守音乐平台用户协议与当地法律法规，不要用于商业用途。',
                  style: TextStyle(
                    color: AppColors.text3,
                    fontSize: 11,
                    height: 1.75,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaPill(String text) {
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            text,
            style: const TextStyle(color: AppColors.text2, fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}
