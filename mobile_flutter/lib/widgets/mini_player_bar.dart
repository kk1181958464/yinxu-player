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

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 58,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 10, 4),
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
                          size: 40,
                          radius: 10,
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
                                  fontSize: 13,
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
                GestureDetector(
                  onTap: () => player.toggle(),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(
                      color: AppColors.text,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: player.loading
                        ? const SizedBox(
                            width: 15,
                            height: 15,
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
                            size: 20,
                          ),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: player.queue.isNotEmpty ? () => player.next() : null,
                  behavior: HitTestBehavior.opaque,
                  child: const SizedBox(
                    width: 34,
                    height: 40,
                    child: Icon(
                      Icons.skip_next_rounded,
                      color: AppColors.text,
                      size: 23,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // 细进度条同时充当播控区与菜单区的轻盈自然过渡（无额外硬分割线）
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 2,
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: Colors.white.withValues(alpha: 0.07),
                color: AppColors.accent,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
