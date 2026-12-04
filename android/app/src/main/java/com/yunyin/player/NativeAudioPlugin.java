package com.yunyin.player;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import androidx.core.content.ContextCompat;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Native URL streaming player (MediaPlayer).
 * Plays cleartext http:// KuGou CDN URLs, manages AudioFocus + Bluetooth noisy events,
 * and natively advances through a preloaded upcoming queue so screen-off playback never stalls
 * waiting for a throttled/frozen WebView.
 */
@CapacitorPlugin(name = "NativeAudio")
public class NativeAudioPlugin extends Plugin {

    private static final class TrackItem {
        final String id;
        final int index;
        final String hash;
        final List<String> urls;
        final String title;
        final String artist;
        final String cover;
        final long durationMs;
        final float volume;

        TrackItem(
            String id,
            int index,
            String hash,
            List<String> urls,
            String title,
            String artist,
            String cover,
            long durationMs,
            float volume
        ) {
            this.id = id == null ? "" : id;
            this.index = index;
            this.hash = hash == null ? "" : hash;
            this.urls = urls;
            this.title = title == null ? "" : title;
            this.artist = artist == null ? "" : artist;
            this.cover = cover == null ? "" : cover;
            this.durationMs = Math.max(0, durationMs);
            this.volume = volume;
        }
    }

    private MediaPlayer player;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private boolean tickRunning = false;
    private boolean uiVisible = true;
    private int playGeneration = 0;
    private PluginCall pendingPlayCall;
    private long lastMediaTick = 0;

    private TrackItem currentTrack;
    private final Deque<TrackItem> upcomingQueue = new ArrayDeque<>();
    private boolean repeatOne = false;
    private boolean isPreparing = false;
    private boolean completed = false;
    private float currentVolume = 1f;
    private boolean ducked = false;
    private boolean resumeOnFocusGain = false;
    private boolean hasAudioFocus = false;
    private Runnable prepareTimeoutRunnable;

    private AudioManager audioManager;
    private AudioFocusRequest audioFocusRequest;
    private boolean noisyReceiverRegistered = false;

    private final AudioManager.OnAudioFocusChangeListener focusChangeListener = focusChange ->
        handler.post(() -> handleAudioFocusChange(focusChange));

    private final BroadcastReceiver noisyReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (intent != null && AudioManager.ACTION_AUDIO_BECOMING_NOISY.equals(intent.getAction())) {
                handler.post(() -> {
                    resumeOnFocusGain = false;
                    if (isPlayingSafe()) {
                        pauseInternal();
                    }
                });
            }
        }
    };

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            if (!tickRunning) return;
            if (uiVisible) {
                emitStatus("timeupdate");
            }
            long now = System.currentTimeMillis();
            if (now - lastMediaTick >= 1000) {
                lastMediaTick = now;
                PlaybackService.updatePosition((long) (safePosition() * 1000));
            }
            handler.postDelayed(this, uiVisible ? 250 : 1000);
        }
    };

    private Context appContext() {
        Context ctx = getContext();
        return ctx != null ? ctx.getApplicationContext() : null;
    }

    private AudioAttributes musicAttributes() {
        return new AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build();
    }

    private void ensureNoisyReceiver() {
        if (noisyReceiverRegistered) return;
        Context ctx = appContext();
        if (ctx == null) return;
        try {
            IntentFilter filter = new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
            ContextCompat.registerReceiver(ctx, noisyReceiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED);
            noisyReceiverRegistered = true;
        } catch (Exception ignored) {
            // ignore
        }
    }

    private void unregisterNoisyReceiver() {
        if (!noisyReceiverRegistered) return;
        noisyReceiverRegistered = false;
        Context ctx = appContext();
        if (ctx == null) return;
        try {
            ctx.unregisterReceiver(noisyReceiver);
        } catch (Exception ignored) {
            // ignore
        }
    }

    private boolean requestAudioFocus() {
        if (hasAudioFocus) return true;
        Context ctx = appContext();
        if (ctx == null) return true;
        if (audioManager == null) {
            audioManager = (AudioManager) ctx.getSystemService(Context.AUDIO_SERVICE);
        }
        if (audioManager == null) return true;
        int result;
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                if (audioFocusRequest == null) {
                    audioFocusRequest = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                        .setAudioAttributes(musicAttributes())
                        .setWillPauseWhenDucked(false)
                        .setOnAudioFocusChangeListener(focusChangeListener)
                        .build();
                }
                result = audioManager.requestAudioFocus(audioFocusRequest);
            } else {
                result = audioManager.requestAudioFocus(
                    focusChangeListener,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN
                );
            }
            hasAudioFocus = (result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED);
            if (hasAudioFocus) {
                ducked = false;
            }
            return hasAudioFocus;
        } catch (Exception ignored) {
            return true;
        }
    }

    private void abandonAudioFocus() {
        resumeOnFocusGain = false;
        ducked = false;
        if (!hasAudioFocus || audioManager == null) return;
        hasAudioFocus = false;
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                if (audioFocusRequest != null) {
                    audioManager.abandonAudioFocusRequest(audioFocusRequest);
                }
            } else {
                audioManager.abandonAudioFocus(focusChangeListener);
            }
        } catch (Exception ignored) {
            // ignore
        }
    }

    private void handleAudioFocusChange(int focusChange) {
        switch (focusChange) {
            case AudioManager.AUDIOFOCUS_LOSS:
                resumeOnFocusGain = false;
                ducked = false;
                hasAudioFocus = false;
                if (isPlayingSafe()) {
                    pauseInternal();
                }
                break;
            case AudioManager.AUDIOFOCUS_LOSS_TRANSIENT:
                if (isPlayingSafe()) {
                    resumeOnFocusGain = true;
                    pauseInternal();
                }
                break;
            case AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK:
                ducked = true;
                applyPlayerVolume();
                break;
            case AudioManager.AUDIOFOCUS_GAIN:
                hasAudioFocus = true;
                ducked = false;
                applyPlayerVolume();
                if (resumeOnFocusGain) {
                    resumeOnFocusGain = false;
                    resumeInternal();
                }
                break;
            default:
                break;
        }
    }

    private void applyPlayerVolume() {
        if (player == null) return;
        float v = ducked ? currentVolume * 0.25f : currentVolume;
        if (v < 0f) v = 0f;
        if (v > 1f) v = 1f;
        try {
            player.setVolume(v, v);
        } catch (Exception ignored) {
            // ignore
        }
    }

    private void cancelPrepareTimeout() {
        if (prepareTimeoutRunnable != null) {
            handler.removeCallbacks(prepareTimeoutRunnable);
            prepareTimeoutRunnable = null;
        }
    }

    private double safeDuration() {
        try {
            if (player == null || isPreparing) return currentTrack != null ? currentTrack.durationMs / 1000.0 : 0;
            int d = player.getDuration();
            if (d > 0) return d / 1000.0;
            return currentTrack != null ? currentTrack.durationMs / 1000.0 : 0;
        } catch (Exception e) {
            return currentTrack != null ? currentTrack.durationMs / 1000.0 : 0;
        }
    }

    private double safePosition() {
        try {
            if (player == null || isPreparing) return 0;
            int p = player.getCurrentPosition();
            return p >= 0 ? p / 1000.0 : 0;
        } catch (Exception e) {
            return 0;
        }
    }

    private boolean isPlayingSafe() {
        try {
            return player != null && !isPreparing && player.isPlaying();
        } catch (Exception e) {
            return false;
        }
    }

    private JSObject buildStatusPayload(boolean playingOverride) {
        JSObject data = new JSObject();
        data.put("currentTime", safePosition());
        data.put("duration", safeDuration());
        data.put("playing", playingOverride);
        data.put("hasPlayer", player != null && !completed);
        if (currentTrack != null) {
            data.put("trackId", currentTrack.id);
            data.put("index", currentTrack.index);
            data.put("hash", currentTrack.hash);
        }
        return data;
    }

    private void emitStatus(String event) {
        notifyListeners(event, buildStatusPayload(isPlayingSafe()));
    }

    private void startTick() {
        if (tickRunning) return;
        tickRunning = true;
        lastMediaTick = System.currentTimeMillis();
        handler.post(tick);
    }

    private void stopTick() {
        tickRunning = false;
        handler.removeCallbacks(tick);
    }

    private void rejectPendingPlay(String reason) {
        PluginCall call = pendingPlayCall;
        pendingPlayCall = null;
        if (call != null) {
            call.reject(reason);
        }
    }

    private void resetPlayerOnly() {
        stopTick();
        cancelPrepareTimeout();
        isPreparing = false;
        completed = false;
        if (player != null) {
            try {
                player.setOnPreparedListener(null);
                player.setOnCompletionListener(null);
                player.setOnErrorListener(null);
            } catch (Exception ignored) {}
            try {
                player.reset();
            } catch (Exception ignored) {}
            try {
                player.release();
            } catch (Exception ignored) {}
            player = null;
        }
    }

    private void startTrack(
        TrackItem item,
        int candidateIndex,
        int gen,
        boolean isAutoAdvance,
        PluginCall call,
        String lastError
    ) {
        if (gen != playGeneration) {
            if (call != null && pendingPlayCall == call) {
                pendingPlayCall = null;
                call.reject("aborted");
            }
            return;
        }

        if (item == null || item.urls == null || candidateIndex >= item.urls.size()) {
            String errMsg = lastError != null ? lastError : "all candidates failed";
            if (call != null) {
                if (pendingPlayCall == call) {
                    pendingPlayCall = null;
                }
                call.reject(errMsg);
                return;
            }
            if (isAutoAdvance) {
                // 当前预加载曲目全部候选地址都失败时，继续尝试队列中的下一首
                advanceToNextUpcoming(gen);
                return;
            }
            Context ctx = appContext();
            if (ctx != null) {
                PlaybackService.updateState(ctx, false, 0, 0);
            }
            JSObject data = new JSObject();
            data.put("message", errMsg);
            notifyListeners("error", data);
            return;
        }

        final String url = item.urls.get(candidateIndex);
        if (url == null || url.isEmpty()) {
            startTrack(item, candidateIndex + 1, gen, isAutoAdvance, call, lastError);
            return;
        }

        Context ctx = appContext();
        PlaybackService.keepAwakeForTransition();
        resetPlayerOnly();
        ensureNoisyReceiver();
        requestAudioFocus();

        currentTrack = item;
        currentVolume = item.volume;
        isPreparing = true;
        completed = false;
        if (call != null) {
            pendingPlayCall = call;
        }

        if (ctx != null) {
            PlaybackService.setTransitioning(
                ctx,
                item.title,
                item.artist,
                item.cover,
                item.durationMs
            );
        }

        try {
            player = new MediaPlayer();
            if (ctx != null) {
                player.setWakeMode(ctx, PowerManager.PARTIAL_WAKE_LOCK);
            }
            player.setAudioAttributes(musicAttributes());

            player.setOnPreparedListener(mp -> {
                if (gen != playGeneration) {
                    if (call != null && pendingPlayCall == call) {
                        pendingPlayCall = null;
                        call.reject("aborted");
                    }
                    return;
                }
                cancelPrepareTimeout();
                isPreparing = false;
                completed = false;
                try {
                    applyPlayerVolume();
                    mp.start();
                    startTick();
                    long durMs = (long) (safeDuration() * 1000);
                    if (durMs <= 0) durMs = item.durationMs;
                    Context serviceCtx = appContext();
                    if (serviceCtx != null) {
                        PlaybackService.show(
                            serviceCtx,
                            item.title,
                            item.artist,
                            item.cover,
                            durMs,
                            true,
                            0
                        );
                    }
                    if (isAutoAdvance) {
                        notifyListeners("trackAdvanced", buildStatusPayload(true));
                    }
                    notifyListeners("playing", buildStatusPayload(true));
                    if (call != null && pendingPlayCall == call) {
                        pendingPlayCall = null;
                        call.resolve();
                    }
                } catch (Exception e) {
                    startTrack(
                        item,
                        candidateIndex + 1,
                        gen,
                        isAutoAdvance,
                        call,
                        "start failed: " + e.getMessage()
                    );
                }
            });

            player.setOnCompletionListener(mp -> {
                if (gen != playGeneration) return;
                handleTrackCompleted(mp, gen);
            });

            player.setOnErrorListener((mp, what, extra) -> {
                if (gen != playGeneration) return true;
                String msg = "MediaPlayer error what=" + what + " extra=" + extra;
                if (isPreparing) {
                    cancelPrepareTimeout();
                    startTrack(item, candidateIndex + 1, gen, isAutoAdvance, call, msg);
                    return true;
                }
                stopTick();
                PlaybackService.keepAwakeForTransition();
                Context serviceCtx = appContext();
                if (serviceCtx != null) {
                    PlaybackService.updateState(serviceCtx, false, 0, 0);
                }
                if (call != null && pendingPlayCall == call) {
                    pendingPlayCall = null;
                    call.reject(msg);
                }
                JSObject data = new JSObject();
                data.put("message", msg);
                notifyListeners("error", data);
                return true;
            });

            long timeoutMs = url.contains("/song/audio-proxy/") ? 15000L : 10000L;
            prepareTimeoutRunnable = () -> {
                if (gen != playGeneration || !isPreparing) return;
                startTrack(
                    item,
                    candidateIndex + 1,
                    gen,
                    isAutoAdvance,
                    call,
                    "原生播放超时"
                );
            };
            handler.postDelayed(prepareTimeoutRunnable, timeoutMs);

            player.setDataSource(url);
            player.prepareAsync();
        } catch (Exception e) {
            cancelPrepareTimeout();
            startTrack(
                item,
                candidateIndex + 1,
                gen,
                isAutoAdvance,
                call,
                "play failed: " + e.getMessage()
            );
        }
    }

    private void handleTrackCompleted(MediaPlayer mp, int gen) {
        stopTick();
        completed = true;
        // 同步拿住 CPU/Wi-Fi 唤醒锁，避免 MediaPlayer 释放锁后机器立刻休眠
        PlaybackService.keepAwakeForTransition();

        // 1) 单曲循环：直接在原生层重播，无需等待 WebView
        if (repeatOne && currentTrack != null) {
            try {
                requestAudioFocus();
                mp.seekTo(0);
                applyPlayerVolume();
                mp.start();
                completed = false;
                startTick();
                Context ctx = appContext();
                if (ctx != null) {
                    long durMs = (long) (safeDuration() * 1000);
                    PlaybackService.show(
                        ctx,
                        currentTrack.title,
                        currentTrack.artist,
                        currentTrack.cover,
                        durMs > 0 ? durMs : currentTrack.durationMs,
                        true,
                        0
                    );
                }
                notifyListeners("playing", buildStatusPayload(true));
                return;
            } catch (Exception ignored) {
                startTrack(currentTrack, 0, ++playGeneration, false, null, null);
                return;
            }
        }

        // 2) 优先从原生预加载队列直接续播，彻底绕开熄屏后 WebView JS 冻结问题
        if (!upcomingQueue.isEmpty()) {
            advanceToNextUpcoming(++playGeneration);
            return;
        }

        // 3) 兜底：若队列尚未预加载，保持 STATE_BUFFERING + ongoing，通知 JS 取下一首
        Context ctx = appContext();
        if (ctx != null) {
            PlaybackService.setTransitioning(ctx, null, null, null, 0);
        }
        JSObject data = buildStatusPayload(false);
        data.put("currentTime", 0);
        notifyListeners("ended", data);
    }

    private void advanceToNextUpcoming(int gen) {
        TrackItem next = upcomingQueue.pollFirst();
        if (next == null) {
            Context ctx = appContext();
            if (ctx != null) {
                PlaybackService.setTransitioning(ctx, null, null, null, 0);
            }
            JSObject data = buildStatusPayload(false);
            data.put("currentTime", 0);
            notifyListeners("ended", data);
            return;
        }
        startTrack(next, 0, gen, true, null, null);
    }

    private void pauseInternal() {
        try {
            if (player != null && !isPreparing && player.isPlaying()) {
                player.pause();
            }
        } catch (Exception ignored) {}
        stopTick();
        Context ctx = appContext();
        if (ctx != null) {
            PlaybackService.updateState(
                ctx,
                false,
                (long) (safePosition() * 1000),
                (long) (safeDuration() * 1000)
            );
        }
        notifyListeners("paused", buildStatusPayload(false));
        notifyListeners("timeupdate", buildStatusPayload(false));
    }

    private boolean resumeInternal() {
        if (player == null || isPreparing || completed) {
            return false;
        }
        try {
            requestAudioFocus();
            applyPlayerVolume();
            player.start();
            startTick();
            Context ctx = appContext();
            if (ctx != null) {
                PlaybackService.updateState(
                    ctx,
                    true,
                    (long) (safePosition() * 1000),
                    (long) (safeDuration() * 1000)
                );
            }
            notifyListeners("playing", buildStatusPayload(true));
            return true;
        } catch (Exception ignored) {
            return false;
        }
    }

    private void seekInternal(long positionMs) {
        if (player == null || isPreparing) return;
        try {
            int ms = (int) Math.max(0, positionMs);
            player.seekTo(ms);
            Context ctx = appContext();
            if (ctx != null) {
                PlaybackService.updateState(
                    ctx,
                    isPlayingSafe(),
                    ms,
                    (long) (safeDuration() * 1000)
                );
            }
            emitStatus("timeupdate");
        } catch (Exception ignored) {
            // ignore
        }
    }

    private List<String> extractUrls(JSObject obj) {
        List<String> list = new ArrayList<>();
        try {
            JSONArray arr = obj.optJSONArray("urls");
            if (arr != null) {
                for (int i = 0; i < arr.length(); i++) {
                    String u = arr.optString(i, "");
                    if (u != null && !u.isEmpty() && !list.contains(u)) {
                        list.add(u);
                    }
                }
            }
        } catch (Exception ignored) {}
        String single = obj.getString("url");
        if (single != null && !single.isEmpty() && !list.contains(single)) {
            list.add(0, single);
        }
        return list;
    }

    private float clampVolume(Double volObj, boolean muted) {
        float v = muted ? 0f : (volObj != null ? volObj.floatValue() : 1f);
        if (v < 0f) v = 0f;
        if (v > 1f) v = 1f;
        return v;
    }

    @Override
    public void load() {
        PlaybackService.setControlListener((action, positionMs) ->
            handler.post(() -> handleMediaControl(action, positionMs))
        );
    }

    private void handleMediaControl(String action, long positionMs) {
        // 熄屏/锁屏时蓝牙或通知栏控制尽可能直接在原生层生效，避免等冻结的 WebView
        if ("pause".equals(action) || "stop".equals(action)) {
            resumeOnFocusGain = false;
            if (player != null && !isPreparing && isPlayingSafe()) {
                pauseInternal();
                return;
            }
        } else if ("play".equals(action)) {
            if (resumeInternal()) {
                return;
            }
        } else if ("seek".equals(action)) {
            if (player != null && !isPreparing) {
                seekInternal(positionMs);
                return;
            }
        } else if ("next".equals(action)) {
            if (!upcomingQueue.isEmpty()) {
                rejectPendingPlay("aborted");
                advanceToNextUpcoming(++playGeneration);
                return;
            }
        }

        JSObject data = new JSObject();
        data.put("action", action);
        data.put("position", positionMs / 1000.0);
        notifyListeners("mediaControl", data);
    }

    @PluginMethod
    public void play(PluginCall call) {
        List<String> urls = extractUrls(call.getData());
        if (urls.isEmpty()) {
            call.reject("url is required");
            return;
        }
        String id = call.getString("id", "");
        Integer idxObj = call.getInt("index", -1);
        int index = idxObj != null ? idxObj : -1;
        String hash = call.getString("hash", "");
        String mediaTitle = call.getString("title", "");
        String mediaArtist = call.getString("artist", "");
        String mediaCover = call.getString("cover", "");
        Double durationObj = call.getDouble("duration", 0.0);
        long mediaDurationMs = durationObj == null ? 0 : Math.max(0, (long) (durationObj * 1000));
        float volume = clampVolume(call.getDouble("volume"), Boolean.TRUE.equals(call.getBoolean("muted", false)));

        final TrackItem item = new TrackItem(
            id,
            index,
            hash,
            urls,
            mediaTitle,
            mediaArtist,
            mediaCover,
            mediaDurationMs,
            volume
        );

        handler.post(() -> {
            resumeOnFocusGain = false;
            rejectPendingPlay("aborted");
            upcomingQueue.clear();
            int gen = ++playGeneration;
            startTrack(item, 0, gen, false, call, null);
        });
    }

    @PluginMethod
    public void setUpcomingTracks(PluginCall call) {
        JSArray tracksArr = call.getArray("tracks");
        final List<TrackItem> parsed = new ArrayList<>();
        if (tracksArr != null) {
            for (int i = 0; i < tracksArr.length(); i++) {
                try {
                    JSONObject raw = tracksArr.getJSONObject(i);
                    JSObject obj = JSObject.fromJSONObject(raw);
                    List<String> urls = extractUrls(obj);
                    if (urls.isEmpty()) continue;
                    String id = obj.getString("id", "");
                    Integer idxObj = obj.getInteger("index", -1);
                    int index = idxObj != null ? idxObj : -1;
                    String hash = obj.getString("hash", "");
                    String title = obj.getString("title", "");
                    String artist = obj.getString("artist", "");
                    String cover = obj.getString("cover", "");
                    double durSec = obj.optDouble("duration", 0.0);
                    long durMs = Double.isNaN(durSec) || durSec <= 0 ? 0 : (long) (durSec * 1000);
                    parsed.add(
                        new TrackItem(id, index, hash, urls, title, artist, cover, durMs, currentVolume)
                    );
                } catch (Exception ignored) {
                    // skip malformed item
                }
            }
        }
        handler.post(() -> {
            upcomingQueue.clear();
            upcomingQueue.addAll(parsed);
            call.resolve();
        });
    }

    @PluginMethod
    public void setRepeatOne(PluginCall call) {
        final boolean enabled = Boolean.TRUE.equals(call.getBoolean("enabled", false));
        handler.post(() -> {
            repeatOne = enabled;
            call.resolve();
        });
    }

    @PluginMethod
    public void pause(PluginCall call) {
        handler.post(() -> {
            resumeOnFocusGain = false;
            pauseInternal();
            call.resolve();
        });
    }

    @PluginMethod
    public void resume(PluginCall call) {
        handler.post(() -> {
            resumeOnFocusGain = false;
            boolean ok = resumeInternal();
            JSObject result = new JSObject();
            result.put("resumed", ok);
            call.resolve(result);
        });
    }

    /**
     * 停止当前曲目。默认保留前台服务和 MediaSession：切歌时若把服务停掉，
     * 安卓 12+ 不允许在后台重新拉起前台服务，熄屏后锁屏卡片和蓝牙按键就失效了。
     * transitioning=true 表示切歌过渡，保持 STATE_BUFFERING + ongoing，不误报 PAUSED。
     * 只有 release=true（退出登录等）才真正结束服务并释放音频焦点。
     */
    @PluginMethod
    public void stop(PluginCall call) {
        final boolean release = Boolean.TRUE.equals(call.getBoolean("release", false));
        final boolean transitioning = Boolean.TRUE.equals(call.getBoolean("transitioning", false));
        handler.post(() -> {
            playGeneration++;
            resumeOnFocusGain = false;
            rejectPendingPlay("aborted");
            resetPlayerOnly();
            Context ctx = appContext();
            if (release) {
                currentTrack = null;
                upcomingQueue.clear();
                abandonAudioFocus();
                if (ctx != null) PlaybackService.stop(ctx);
            } else if (transitioning) {
                if (ctx != null) {
                    PlaybackService.setTransitioning(ctx, null, null, null, 0);
                }
            } else {
                PlaybackService.keepAwakeForTransition();
                if (ctx != null) {
                    PlaybackService.updateState(ctx, false, 0, 0);
                }
            }
            JSObject data = new JSObject();
            data.put("currentTime", 0);
            data.put("duration", 0);
            data.put("playing", false);
            data.put("hasPlayer", false);
            notifyListeners("timeupdate", data);
            call.resolve();
        });
    }

    @PluginMethod
    public void seek(PluginCall call) {
        Double time = call.getDouble("time");
        if (time == null) {
            call.reject("time is required");
            return;
        }
        final long ms = (long) Math.max(0, time * 1000);
        handler.post(() -> {
            seekInternal(ms);
            call.resolve();
        });
    }

    @PluginMethod
    public void setVolume(PluginCall call) {
        final float fv = clampVolume(
            call.getDouble("volume"),
            Boolean.TRUE.equals(call.getBoolean("muted", false))
        );
        handler.post(() -> {
            currentVolume = fv;
            applyPlayerVolume();
            call.resolve();
        });
    }

    @PluginMethod
    public void getStatus(PluginCall call) {
        handler.post(() -> call.resolve(buildStatusPayload(isPlayingSafe())));
    }

    @Override
    protected void handleOnResume() {
        super.handleOnResume();
        handler.post(() -> {
            uiVisible = true;
            if (currentTrack != null || player != null) {
                emitStatus("timeupdate");
            }
        });
    }

    @Override
    protected void handleOnPause() {
        super.handleOnPause();
        handler.post(() -> uiVisible = false);
    }

    @Override
    protected void handleOnStop() {
        super.handleOnStop();
        handler.post(() -> uiVisible = false);
    }

    @Override
    protected void handleOnDestroy() {
        PlaybackService.setControlListener(null);
        unregisterNoisyReceiver();
        abandonAudioFocus();
        Context ctx = appContext();
        if (ctx != null) PlaybackService.stop(ctx);
        resetPlayerOnly();
        upcomingQueue.clear();
        currentTrack = null;
        super.handleOnDestroy();
    }
}
