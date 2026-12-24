import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../models/song.dart';
import '../providers/app_provider.dart';
import '../providers/player_provider.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';

Future<void> showMvPlayerSheet(BuildContext context, SongItem song) async {
  if (song.mvHash.isEmpty) return;
  final player = context.read<PlayerProvider>();
  await player.pause();
  if (!context.mounted) return;

  await Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => _MvPlayerSheet(song: song),
      transitionsBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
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

class _MvPlayerSheet extends StatefulWidget {
  final SongItem song;
  const _MvPlayerSheet({required this.song});

  @override
  State<_MvPlayerSheet> createState() => _MvPlayerSheetState();
}

class _MvPlayerSheetState extends State<_MvPlayerSheet> {
  VideoPlayerController? _controller;
  bool _loading = true;
  String _error = '';
  bool _showControls = true;
  bool _landscape = false;
  bool _muted = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _loadMv();
  }

  Future<void> _loadMv() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final api = context.read<AppProvider>().api;
      final url = await api.fetchMvUrl(widget.song.mvHash);
      if (!mounted) return;
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      controller.addListener(_onVideoTick);
      await controller.play();
      setState(() {
        _controller = controller;
        _loading = false;
      });
      _scheduleHideControls();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
        if (_error.isEmpty) _error = 'MV 加载失败';
      });
    }
  }

  void _onVideoTick() {
    if (mounted) setState(() {});
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && (_controller?.value.isPlaying ?? false)) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHideControls();
  }

  Future<void> _togglePlay() async {
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
      _hideTimer?.cancel();
      setState(() => _showControls = true);
    } else {
      if (c.value.position >= c.value.duration && c.value.duration > Duration.zero) {
        await c.seekTo(Duration.zero);
      }
      await c.play();
      _scheduleHideControls();
    }
  }

  Future<void> _toggleMute() async {
    final c = _controller;
    if (c == null) return;
    _muted = !_muted;
    await c.setVolume(_muted ? 0 : 1);
    setState(() {});
  }

  Future<void> _toggleOrientation() async {
    _landscape = !_landscape;
    if (_landscape) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    if (_landscape) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final val = c?.value;
    final durMs = val?.duration.inMilliseconds ?? 0;
    final posMs = (val?.position.inMilliseconds ?? 0).clamp(0, durMs > 0 ? durMs : 1);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        top: !_landscape,
        bottom: !_landscape,
        child: Column(
          children: [
            if (!_landscape)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.text,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${widget.song.artist} · MV',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.text2, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, color: AppColors.text),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: GestureDetector(
                onTap: _toggleControls,
                behavior: HitTestBehavior.opaque,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (_loading)
                      const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: AppColors.accent, strokeWidth: 2.5),
                          SizedBox(height: 12),
                          Text('正在加载 MV…', style: TextStyle(color: AppColors.text2, fontSize: 13)),
                        ],
                      )
                    else if (_error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.videocam_off_rounded, color: AppColors.text3, size: 42),
                            const SizedBox(height: 12),
                            Text(
                              _error,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.errorText, fontSize: 14),
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: AppColors.accent),
                              onPressed: _loadMv,
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      )
                    else if (c != null && val != null && val.isInitialized) ...[
                      Center(
                        child: AspectRatio(
                          aspectRatio: val.aspectRatio > 0 ? val.aspectRatio : 16 / 9,
                          child: VideoPlayer(c),
                        ),
                      ),
                      if (val.isBuffering)
                        const CircularProgressIndicator(color: AppColors.accent, strokeWidth: 2.5),
                      if (_showControls)
                        Positioned.fill(
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.35),
                            child: Column(
                              children: [
                                if (_landscape)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                    child: Row(
                                      children: [
                                        IconButton(
                                          onPressed: _toggleOrientation,
                                          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                                        ),
                                        Expanded(
                                          child: Text(
                                            '${widget.song.title} - ${widget.song.artist}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                const Spacer(),
                                IconButton(
                                  iconSize: 56,
                                  onPressed: _togglePlay,
                                  icon: Icon(
                                    val.isPlaying
                                        ? Icons.pause_circle_filled_rounded
                                        : Icons.play_circle_fill_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                                const Spacer(),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 0, 12, 12),
                                  child: Column(
                                    children: [
                                      SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 3,
                                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                        ),
                                        child: Slider(
                                          value: durMs > 0 ? posMs / durMs : 0,
                                          onChanged: (v) {
                                            if (durMs > 0) {
                                              c.seekTo(Duration(milliseconds: (v * durMs).round()));
                                              _scheduleHideControls();
                                            }
                                          },
                                        ),
                                      ),
                                      Row(
                                        children: [
                                          Text(
                                            '${formatClock(posMs / 1000)} / ${formatClock(durMs / 1000)}',
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12,
                                              fontFeatures: [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                          const Spacer(),
                                          IconButton(
                                            onPressed: _toggleMute,
                                            icon: Icon(
                                              _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                          ),
                                          IconButton(
                                            onPressed: _toggleOrientation,
                                            icon: Icon(
                                              _landscape
                                                  ? Icons.fullscreen_exit_rounded
                                                  : Icons.fullscreen_rounded,
                                              color: Colors.white,
                                              size: 22,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
