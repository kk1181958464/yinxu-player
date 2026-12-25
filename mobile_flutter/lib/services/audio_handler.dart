// ignore_for_file: experimental_member_use
import 'dart:async';
import 'dart:io';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

class YinxuAudioHandler extends BaseAudioHandler with SeekHandler {
  // 显式关闭 Android Audio Offload，避免部分安卓 14/15/16 机型在蓝牙 A2DP/LE Audio 切换时硬件卸载静音卡死
  final AudioPlayer player = AudioPlayer(
    handleInterruptions: true,
    androidApplyAudioAttributes: true,
    handleAudioSessionActivation: true,
    androidAudioOffloadPreferences: const AndroidAudioOffloadPreferences(
      audioOffloadMode: AndroidAudioOffloadMode.disabled,
    ),
  );

  Future<void> Function()? onTrackCompleted;
  Future<void> Function()? onSkipNext;
  Future<void> Function()? onSkipPrevious;
  Future<void> Function()? onPlayRequestedWhenEmpty;

  bool _transitioning = false;
  bool _completedHandled = false;
  bool _rebindingRoute = false;
  bool _recoveringAudioError = false;
  int _loadToken = 0;
  String? _activeUrl;
  Timer? _routeRebindTimer;

  YinxuAudioHandler() {
    _initSession();
    _bindPlayerStreams();
  }

  Future<void> _initSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      if (Platform.isAndroid) {
        await player.setAndroidAudioAttributes(
          const AndroidAudioAttributes(
            contentType: AndroidAudioContentType.music,
            usage: AndroidAudioUsage.media,
            flags: AndroidAudioFlags.none,
          ),
        );
      }

      // 监听蓝牙耳机/车载/外接音频设备热插拔，防止连接蓝牙后 ExoPlayer AudioTrack 仍停留在旧通道导致无声
      session.devicesChangedEventStream.listen(_onAudioDevicesChanged);
    } catch (_) {}
  }

  bool _isExternalOutput(AudioDevice d) {
    if (!d.isOutput) return false;
    switch (d.type) {
      case AudioDeviceType.bluetoothA2dp:
      case AudioDeviceType.bluetoothLe:
      case AudioDeviceType.bluetoothSco:
      case AudioDeviceType.carAudio:
      case AudioDeviceType.wiredHeadphones:
      case AudioDeviceType.wiredHeadset:
      case AudioDeviceType.usbAudio:
      case AudioDeviceType.hearingAid:
        return true;
      default:
        return false;
    }
  }

  void _onAudioDevicesChanged(AudioDevicesChangedEvent event) {
    final addedExternal = event.devicesAdded.any(_isExternalOutput);
    if (!addedExternal) return;

    _routeRebindTimer?.cancel();
    // 等待系统完成蓝牙 A2DP / LE Audio 通道握手后再刷新焦点与 AudioTrack
    _routeRebindTimer = Timer(const Duration(milliseconds: 450), () {
      unawaited(_handleExternalOutputConnected());
    });
  }

  /// 确保 Android 音频模式为正常媒体路由（清除残留的蓝牙 SCO / 通话模式，防止媒体静音）
  Future<void> _ensureMediaRouteClean() async {
    if (!Platform.isAndroid) return;
    try {
      final am = AndroidAudioManager();
      final mode = await am.getMode();
      // 正在接打电话时不干预，仅清理残留的 VoIP/通信模式
      if (mode == AndroidAudioHardwareMode.inCall) return;
      if (mode == AndroidAudioHardwareMode.inCommunication) {
        await am.setMode(AndroidAudioHardwareMode.normal);
      }
      try {
        if (await am.isBluetoothScoOn()) {
          await am.stopBluetoothSco();
          await am.setBluetoothScoOn(false);
        }
      } catch (_) {}
      try {
        await am.clearCommunicationDevice();
      } catch (_) {}
      try {
        if (await am.isSpeakerphoneOn()) {
          await am.setSpeakerphoneOn(false);
        }
      } catch (_) {}
    } catch (_) {}
  }

  /// 强制重新向系统申请 AudioFocus（绕过 audio_session 缓存旧 audioFocusRequest 导致不重申请的问题）
  Future<void> _refreshAudioFocus({bool forceBounce = false}) async {
    try {
      final session = await AudioSession.instance;
      if (forceBounce) {
        await session.setActive(false);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await session.setActive(true);
    } catch (_) {}
  }

  Future<void> _abandonAudioFocus() async {
    try {
      final session = await AudioSession.instance;
      await session.setActive(false);
    } catch (_) {}
  }

  Future<void> _handleExternalOutputConnected() async {
    if (_rebindingRoute || _transitioning) return;

    // 若当前处于暂停态：清空旧 AudioFocus 缓存，保证下次按播放时真正重新申请焦点并路由到蓝牙
    if (!player.playing) {
      await _ensureMediaRouteClean();
      await _abandonAudioFocus();
      return;
    }

    if (player.audioSource == null) return;

    _rebindingRoute = true;
    _transitioning = true;
    final tokenAtStart = _loadToken;
    try {
      final resumePos = player.position;
      await _ensureMediaRouteClean();
      await player.pause();
      await _refreshAudioFocus(forceBounce: true);
      if (tokenAtStart != _loadToken) return;
      await player.setVolume(1.0);
      // 若有当前地址，通过重新装载在原进度无缝重建 ExoPlayer AudioTrack，彻底解决蓝牙切通道静音
      if (_activeUrl != null && _activeUrl!.isNotEmpty) {
        await player
            .setAudioSource(
              AudioSource.uri(Uri.parse(_activeUrl!)),
              initialPosition: resumePos,
              preload: true,
            )
            .timeout(const Duration(seconds: 12));
      } else {
        await player.seek(resumePos);
      }
      if (tokenAtStart != _loadToken) return;
      _transitioning = false;
      _completedHandled = false;
      unawaited(player.play());
      _broadcastState(player.playbackEvent);
    } catch (_) {
      if (tokenAtStart == _loadToken) {
        _transitioning = false;
        unawaited(player.play());
        _broadcastState(player.playbackEvent);
      }
    } finally {
      _rebindingRoute = false;
    }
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

    // 捕获 ExoPlayer AudioTrack / 渲染器错误并自动恢复一次，防止蓝牙路由切换异常后永久静音
    player.errorStream.listen((_) {
      if (_recoveringAudioError || _transitioning || _rebindingRoute) return;
      if (_activeUrl == null || _activeUrl!.isEmpty) return;
      _recoveringAudioError = true;
      unawaited(_recoverFromPlayerError());
    });
  }

  Future<void> _recoverFromPlayerError() async {
    final tokenAtStart = _loadToken;
    try {
      final resumePos = player.position;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (tokenAtStart != _loadToken || _activeUrl == null) return;
      await _ensureMediaRouteClean();
      await _refreshAudioFocus(forceBounce: true);
      await player.setVolume(1.0);
      await player
          .setAudioSource(
            AudioSource.uri(Uri.parse(_activeUrl!)),
            initialPosition: resumePos,
            preload: true,
          )
          .timeout(const Duration(seconds: 12));
      if (tokenAtStart != _loadToken) return;
      unawaited(player.play());
      _broadcastState(player.playbackEvent);
    } catch (_) {
    } finally {
      _recoveringAudioError = false;
    }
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
    _routeRebindTimer?.cancel();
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

    await _ensureMediaRouteClean();
    if (token != _loadToken) return false;
    if (autoPlay) {
      await _refreshAudioFocus(forceBounce: !player.playing);
      if (token != _loadToken) return false;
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

        _activeUrl = url;
        _transitioning = false;
        _completedHandled = false;
        await player.setVolume(1.0);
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
    await _ensureMediaRouteClean();
    await _refreshAudioFocus(forceBounce: true);
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero);
    }
    _completedHandled = false;
    _transitioning = false;
    await player.setVolume(1.0);
    unawaited(player.play());
    _broadcastState(player.playbackEvent);
  }

  @override
  Future<void> pause() async {
    _routeRebindTimer?.cancel();
    _transitioning = false;
    await player.pause();
    await _abandonAudioFocus();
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
    _routeRebindTimer?.cancel();
    _activeUrl = null;
    _transitioning = false;
    _completedHandled = false;
    await player.stop();
    await _abandonAudioFocus();
    await super.stop();
  }

  Future<void> stopAndClear() async {
    _loadToken++;
    _routeRebindTimer?.cancel();
    _activeUrl = null;
    _transitioning = false;
    _completedHandled = false;
    await player.stop();
    await _abandonAudioFocus();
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
    _routeRebindTimer?.cancel();
    await player.dispose();
  }
}
