import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../providers/player_provider.dart';
import '../theme/app_theme.dart';
import 'cover_art.dart';
import 'full_player_sheet.dart';

class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final song = player.currentSong;
    if (song == null) return const SizedBox.shrink();

    final durMs = player.duration.inMilliseconds;
    final posMs = player.position.inMilliseconds;
    final progress = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;

    return Container(
      height: 64,
      decoration: const BoxDecoration(
        color: AppColors.bgPlayer,
        border: Border(top: BorderSide(color: AppColors.hairline, width: 1)),
      ),
      child: Stack(
        children: [
          // 顶部 2px 红线进度条
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 2,
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              color: AppColors.accent,
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => showFullPlayerSheet(context),
                      behavior: HitTestBehavior.opaque,
                      child: Row(
                        children: [
                          CoverArt(
                            url: song.cover,
                            size: 44,
                            radius: 6,
                            fallbackName: song.title,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  song.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.text,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  player.error.isNotEmpty ? player.error : song.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: player.error.isNotEmpty
                                        ? AppColors.errorText
                                        : AppColors.text2,
                                    fontSize: 10.5,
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
                  // 38x38 白色实心圆形播放按钮（与 mobile.css .mobile-player-toggle 1:1）
                  GestureDetector(
                    onTap: () => player.toggle(),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: AppColors.text,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: player.loading
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF111111),
                              ),
                            )
                          : Icon(
                              player.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: const Color(0xFF111111),
                              size: 22,
                            ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: player.queue.isNotEmpty ? () => player.next() : null,
                    behavior: HitTestBehavior.opaque,
                    child: const SizedBox(
                      width: 36,
                      height: 44,
                      child: Icon(
                        Icons.skip_next_rounded,
                        color: AppColors.text,
                        size: 25,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
