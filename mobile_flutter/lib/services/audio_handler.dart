import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

class YinxuAudioHandler extends BaseAudioHandler with SeekHandler {
  final AudioPlayer player = AudioPlayer();

  Future<void> Function()? onTrackCompleted;
  Future<void> Function()? onSkipNext;
  Future<void> Function()? onSkipPrevious;
  Future<void> Function()? onPlayRequestedWhenEmpty;

  bool _transitioning = false;
  bool _completedHandled = false;
  int _loadToken = 0;

  YinxuAudioHandler() {
    _initSession();
    _bindPlayerStreams();
  }

  Future<void> _initSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}
  }

  void _bindPlayerStreams() {
    player.playbackEventStream.listen((event) {
      if (event.processingState == ProcessingState.completed) {
        if (!_completedHandled && !_transitioning) {
          _completedHandled = true;
          if (player.loopMode != LoopMode.one) {
            // 切歌期间保持 playing=true + buffering，避免 Android 释放前台服务/唤醒锁，
            // 也避免蓝牙 AVRCP 收到短暂的 PAUSED 状态导致设备断流。
            _transitioning = true;
            _broadcastState(event);
            final cb = onTrackCompleted;
            if (cb != null) {
              unawaited(cb());
            } else {
              _transitioning = false;
              _broadcastState(event);
            }
            return;
          }
        }
        if (_transitioning) return;
      } else if (event.processingState == ProcessingState.ready) {
        _completedHandled = false;
      }
      _broadcastState(event);
    });

    player.playingStream.listen((_) {
      _broadcastState(player.playbackEvent);
    });

    player.durationStream.listen((dur) {
      final current = mediaItem.value;
      if (current != null && dur != null && dur > Duration.zero && current.duration != dur) {
        mediaItem.add(current.copyWith(duration: dur));
      }
    });
  }

  AudioProcessingState _mapProcessingState(ProcessingState state) {
    switch (state) {
      case ProcessingState.idle:
        return AudioProcessingState.idle;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  void _broadcastState(PlaybackEvent event) {
    final isPlaying = _transitioning ? true : player.playing;
    final procState = _transitioning
        ? AudioProcessingState.buffering
        : _mapProcessingState(event.processingState);

    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.playPause,
          MediaAction.play,
          MediaAction.pause,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: procState,
        playing: isPlaying,
        updatePosition: _transitioning ? Duration.zero : player.position,
        bufferedPosition: _transitioning ? Duration.zero : player.bufferedPosition,
        speed: player.speed,
        queueIndex: 0,
      ),
    );
  }

  int beginTransition(MediaItem item) {
    final token = ++_loadToken;
    _transitioning = true;
    _completedHandled = false;
    mediaItem.add(item);
    _broadcastState(player.playbackEvent);
    return token;
  }

  void abortTransition(int token) {
    if (token != _loadToken) return;
    _transitioning = false;
    _broadcastState(player.playbackEvent);
  }

  bool isCurrentToken(int token) => token == _loadToken;

  Future<bool> playFromCandidates(
    List<String> urls, {
    required int token,
    Duration? initialPosition,
    bool autoPlay = true,
  }) async {
    if (urls.isEmpty) {
      abortTransition(token);
      throw Exception('未获取到可播放的音频地址');
    }

    Object? lastErr;
    for (final url in urls) {
      if (token != _loadToken) return false;
      try {
        await player
            .setAudioSource(
              AudioSource.uri(Uri.parse(url)),
              initialPosition: initialPosition,
              preload: true,
            )
            .timeout(const Duration(seconds: 15));

        if (token != _loadToken) return false;

        _transitioning = false;
        _completedHandled = false;
        if (autoPlay) {
          // just_audio 的 play() 会在暂停/结束时才 resolve，不能 await
          unawaited(player.play());
        }
        _broadcastState(player.playbackEvent);
        return true;
      } catch (e) {
        lastErr = e;
      }
    }

    if (token == _loadToken) {
      _transitioning = false;
      _broadcastState(player.playbackEvent);
    }
    throw lastErr ?? Exception('音频加载失败');
  }

  Future<void> setLoopOne(bool loopOne) async {
    await player.setLoopMode(loopOne ? LoopMode.one : LoopMode.off);
  }

  @override
  Future<void> play() async {
    if (player.audioSource == null) {
      if (onPlayRequestedWhenEmpty != null) {
        await onPlayRequestedWhenEmpty!();
      }
      return;
    }
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero);
    }
    _completedHandled = false;
    _transitioning = false;
    unawaited(player.play());
    _broadcastState(player.playbackEvent);
  }

  @override
  Future<void> pause() async {
    _transitioning = false;
    await player.pause();
    _broadcastState(player.playbackEvent);
  }

  @override
  Future<void> seek(Duration position) async {
    await player.seek(position);
    _broadcastState(player.playbackEvent);
  }

  @override
  Future<void> skipToNext() async {
    if (onSkipNext != null) {
      await onSkipNext!();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (onSkipPrevious != null) {
      await onSkipPrevious!();
    }
  }

  @override
  Future<void> stop() async {
    _loadToken++;
    _transitioning = false;
    _completedHandled = false;
    await player.stop();
    await super.stop();
  }

  Future<void> stopAndClear() async {
    _loadToken++;
    _transitioning = false;
    _completedHandled = false;
    await player.stop();
    mediaItem.add(null);
    playbackState.add(
      playbackState.value.copyWith(
        playing: false,
        processingState: AudioProcessingState.idle,
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
      ),
    );
  }

  Future<void> disposePlayer() async {
    await player.dispose();
  }
}
