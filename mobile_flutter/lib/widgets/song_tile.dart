import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/song.dart';
import '../providers/player_provider.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'cover_art.dart';
import 'mv_player_sheet.dart';
import 'playlist_picker_sheet.dart';
import 'ui_primitives.dart';

class SongListHeader extends StatelessWidget {
  final bool hasAction;
  const SongListHeader({super.key, this.hasAction = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.055), width: 1),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 26,
            child: Text(
              '#',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.text3, fontSize: 10.5),
            ),
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '标题',
              style: TextStyle(
                color: AppColors.text3,
                fontSize: 10.5,
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(width: 8),
          const SizedBox(
            width: 44,
            child: Align(
              alignment: Alignment.centerRight,
              child: Icon(Icons.access_time_rounded, size: 13, color: AppColors.text3),
            ),
          ),
          if (hasAction) const SizedBox(width: 34),
        ],
      ),
    );
  }
}

class SongTile extends StatelessWidget {
  final SongItem song;
  final List<SongItem> contextQueue;
  final int indexNumber;
  final bool showAddToPlaylist;
  final VoidCallback? onDelete;

  const SongTile({
    super.key,
    required this.song,
    required this.contextQueue,
    required this.indexNumber,
    this.showAddToPlaylist = false,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final active = player.isCurrentSong(song);
    final unavailable = player.isUnavailable(song);
    final isPlaying = active && player.playing;
    final hasAction = showAddToPlaylist || onDelete != null;
    final durText =
        song.durationSeconds > 0 ? formatClock(song.durationSeconds.toDouble()) : '--:--';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (active) {
            player.toggle();
          } else {
            player.playSong(song, contextQueue);
          }
        },
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 54,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                // 序号 / 均衡器动画
                SizedBox(
                  width: 26,
                  child: Center(
                    child: isPlaying
                        ? const EqualizerBars()
                        : Text(
                            '$indexNumber',
                            style: TextStyle(
                              color: active ? AppColors.accent : AppColors.text3,
                              fontSize: 12,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 8),

                // 封面 + 歌名 + 艺人
                Expanded(
                  child: Opacity(
                    opacity: unavailable ? 0.4 : 1.0,
                    child: Row(
                      children: [
                        CoverArt(
                          url: song.cover,
                          size: 38,
                          radius: 4,
                          fallbackName: song.title,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      song.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: active ? AppColors.accent : AppColors.text,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (unavailable) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 0.5,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: AppColors.text3,
                                          width: 0.9,
                                        ),
                                      ),
                                      child: const Text(
                                        '已下架',
                                        style: TextStyle(
                                          color: AppColors.text3,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w500,
                                          height: 1.3,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (song.mvHash.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    GestureDetector(
                                      onTap: () => showMvPlayerSheet(context, song),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 0.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.accent.withValues(alpha: 0.1),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(
                                            color: AppColors.accent.withValues(alpha: 0.5),
                                            width: 0.9,
                                          ),
                                        ),
                                        child: const Text(
                                          'MV',
                                          style: TextStyle(
                                            color: AppColors.accent,
                                            fontSize: 9,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.4,
                                            height: 1.3,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2.5),
                              Text(
                                song.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.text2,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(width: 8),

                // 时长
                Opacity(
                  opacity: unavailable ? 0.4 : 1.0,
                  child: SizedBox(
                    width: 44,
                    child: Text(
                      durText,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: AppColors.text3,
                        fontSize: 11,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),

                // 可选操作按钮（搜索页 + / 歌单页 删除）
                if (hasAction) ...[
                  const SizedBox(width: 6),
                  if (showAddToPlaylist)
                    GestureDetector(
                      onTap: () => showPlaylistPickerSheet(context, song),
                      behavior: HitTestBehavior.opaque,
                      child: const SizedBox(
                        width: 28,
                        height: 28,
                        child: Icon(Icons.add_rounded, color: AppColors.text3, size: 17),
                      ),
                    )
                  else if (onDelete != null)
                    GestureDetector(
                      onTap: onDelete,
                      behavior: HitTestBehavior.opaque,
                      child: const SizedBox(
                        width: 28,
                        height: 28,
                        child: Icon(
                          Icons.delete_outline_rounded,
                          color: AppColors.text3,
                          size: 16,
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 28),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
