import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import 'cover_art.dart';
import 'ui_primitives.dart';

Future<void> showPlaylistPickerSheet(BuildContext context, SongItem song) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => _PlaylistPickerDialog(song: song),
  );
}

class _PlaylistPickerDialog extends StatefulWidget {
  final SongItem song;
  const _PlaylistPickerDialog({required this.song});

  @override
  State<_PlaylistPickerDialog> createState() => _PlaylistPickerDialogState();
}

class _PlaylistPickerDialogState extends State<_PlaylistPickerDialog> {
  String _busyId = '';
  String _error = '';
  String _success = '';

  Future<void> _addTo(PlaylistItem pl) async {
    if (_busyId.isNotEmpty) return;
    setState(() {
      _busyId = pl.listid;
      _error = '';
      _success = '';
    });
    final app = context.read<AppProvider>();
    try {
      await app.api.addSongToPlaylist(pl.listid, widget.song);
      app.loadPlaylists();
      if (!mounted) return;
      setState(() {
        _busyId = '';
        _success = '已添加到「${pl.name}」';
      });
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busyId = '';
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final targets = app.playlists.where((p) => p.listid.isNotEmpty).toList();

    return Dialog(
      backgroundColor: AppColors.dialogBg,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 420,
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '添加到歌单',
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.text3, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: _busyId.isEmpty ? () => Navigator.of(context).pop() : null,
                    behavior: HitTestBehavior.opaque,
                    child: const SizedBox(
                      width: 30,
                      height: 30,
                      child: Icon(Icons.close_rounded, color: AppColors.text2, size: 17),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (app.playlistsLoading && targets.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 26),
                  child: Text(
                    '正在加载歌单…',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.text3, fontSize: 12.5),
                  ),
                )
              else if (targets.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 26),
                  child: Text(
                    '还没有可用的歌单',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.text3, fontSize: 12.5),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: targets.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 4),
                    itemBuilder: (_, idx) {
                      final pl = targets[idx];
                      final busy = _busyId == pl.listid;
                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: _busyId.isNotEmpty ? null : () => _addTo(pl),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Row(
                              children: [
                                CoverArt(
                                  url: pl.cover,
                                  size: 38,
                                  radius: 8,
                                  fallbackName: pl.name,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        pl.name,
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
                                        '${pl.count} 首',
                                        style: const TextStyle(
                                          color: AppColors.text3,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  busy ? '添加中…' : '添加',
                                  style: const TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 11,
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
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 12),
                FormErrorBanner(message: _error),
              ],
              if (_success.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _success,
                  style: const TextStyle(color: AppColors.success, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
