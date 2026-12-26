<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import {
  PhCircleNotch,
  PhMusicNote,
  PhPause,
  PhPlay,
  PhQueue,
  PhRepeatOnce,
  PhShuffle,
  PhSkipBack,
  PhSkipForward,
  PhSpeakerHigh,
  PhSpeakerLow,
  PhSpeakerSlash,
  PhTextAa,
  PhX
} from '@phosphor-icons/vue'
import CoverArt from './CoverArt.vue'
import { usePlayerStore } from '../stores/player'
import { formatClock } from '../utils/format'
import { songTitle, songArtist, songCover } from '../api/kugou'
import { useLyrics } from '../composables/useLyrics'
import { useLyricAutoScroll } from '../composables/useLyricAutoScroll'
import { useNavHistory } from '../composables/useNavHistory'

const player = usePlayerStore()
const route = useRoute()
const router = useRouter()
const { back } = useNavHistory()

const queueOpen = ref(false)
const queuePanel = ref<HTMLElement | null>(null)

const lyricsOpen = ref(false)
const lyricsPanel = ref<HTMLElement | null>(null)
const lyricViewport = ref<HTMLElement | null>(null)

const currentSong = computed(() => player.queue[player.currentIndex] || null)
const currentTimeRef = computed(() => player.currentTime)
const { lyricLines, lyricLoading, lyricError, activeLyricIndex } = useLyrics(
  currentSong,
  currentTimeRef,
  lyricsOpen
)

/** 拖动进度条时先本地预览时间，松手再真正 seek，避免高频重缓冲卡音 */
const seeking = ref(false)
const seekDraft = ref(0)

const totalTime = computed(() => player.duration || 0)
const displayTime = computed(() => (seeking.value ? seekDraft.value : player.currentTime))
const progressPct = computed(() => {
  if (!totalTime.value) return '0.00%'
  const pct = Math.min(100, Math.max(0, (displayTime.value / totalTime.value) * 100))
  return `${pct.toFixed(2)}%`
})
const volumePct = computed(() =>
  `${((player.muted ? 0 : player.volume) * 100).toFixed(0)}%`
)

const volumeIcon = computed(() => {
  if (player.muted || player.volume === 0) return PhSpeakerSlash
  if (player.volume < 0.5) return PhSpeakerLow
  return PhSpeakerHigh
})

function onProgressInput(e: Event): void {
  const target = e.target as HTMLInputElement
  seeking.value = true
  seekDraft.value = Number(target.value)
}

function onProgressCommit(e: Event): void {
  const target = e.target as HTMLInputElement
  const value = Number(target.value)
  seeking.value = false
  player.seek(value)
}

function onVolumeInput(e: Event): void {
  const target = e.target as HTMLInputElement
  player.setVolume(Number(target.value) / 100)
}

function playFromQueue(index: number): void {
  const song = player.queue[index]
  if (song) void player.playSong(song)
}

function openNowPlaying(): void {
  if (!player.hasQueue) return
  if (route.name === 'now-playing') {
    if (!back()) void router.push({ name: 'home' })
    return
  }
  void router.push({ name: 'now-playing' })
}

function openQueue(): void {
  lyricsOpen.value = false
  queueOpen.value = !queueOpen.value
}

function openLyrics(): void {
  queueOpen.value = false
  lyricsOpen.value = !lyricsOpen.value
}

function seekLyric(time: number): void {
  player.seek(time)
}

function onKeydown(e: KeyboardEvent): void {
  if (e.key === 'Escape') {
    queueOpen.value = false
    lyricsOpen.value = false
  }
}

watch([queueOpen, lyricsOpen], async ([queue, lyrics]) => {
  if (queue || lyrics) {
    document.addEventListener('keydown', onKeydown)
    await nextTick()
    if (queue) queuePanel.value?.focus()
    else if (lyrics) lyricsPanel.value?.focus()
  } else {
    document.removeEventListener('keydown', onKeydown)
  }
})

watch(
  () => currentSong.value?.hash,
  () => {
    seeking.value = false
  }
)

useLyricAutoScroll(
  lyricViewport,
  '.lyrics-line',
  activeLyricIndex,
  () => lyricsOpen.value,
  () => currentSong.value?.hash
)

onBeforeUnmount(() => {
  document.removeEventListener('keydown', onKeydown)
})
</script>

<template>
  <footer class="player-bar">
    <button
      class="now-playing"
      type="button"
      :disabled="!player.hasQueue"
      :aria-label="route.name === 'now-playing' ? '返回上一页' : '打开正在播放详情'"
      @click="openNowPlaying"
    >
      <CoverArt
        v-if="player.hasQueue"
        class="np-cover"
        :src="player.cover"
        :alt="player.title"
        :icon-size="20"
      />
      <span v-else class="np-cover np-empty-art" aria-hidden="true">
        <PhMusicNote :size="20" weight="fill" />
      </span>
      <div class="np-meta">
        <div class="np-title">{{ player.hasQueue ? player.title : '未在播放' }}</div>
        <div
          class="np-artist"
          :class="{ 'np-error': player.error }"
          :title="player.error || player.artist"
        >
          {{ player.error || player.artist || '从首页或搜索中挑一首歌' }}
        </div>
      </div>
    </button>

    <div class="np-center">
      <div class="np-controls">
        <button
          class="icon-btn"
          :class="{ on: player.playMode === 'shuffle' }"
          type="button"
          title="随机播放"
          aria-label="随机播放"
          :aria-pressed="player.playMode === 'shuffle'"
          @click="player.toggleShuffle()"
        >
          <PhShuffle :size="16" />
        </button>
        <button
          class="icon-btn"
          type="button"
          title="上一首"
          aria-label="上一首"
          :disabled="!player.hasQueue"
          @click="player.prev()"
        >
          <PhSkipBack :size="17" weight="fill" />
        </button>
        <button
          class="play-btn"
          type="button"
          :title="player.playing ? '暂停' : '播放'"
          :aria-label="player.playing ? '暂停' : '播放'"
          :disabled="!player.hasQueue"
          @click="player.toggle()"
        >
          <PhCircleNotch v-if="player.loading" :size="17" class="spinning" />
          <PhPause v-else-if="player.playing" :size="16" weight="fill" />
          <PhPlay v-else :size="16" weight="fill" />
        </button>
        <button
          class="icon-btn"
          type="button"
          title="下一首"
          aria-label="下一首"
          :disabled="!player.hasQueue"
          @click="player.next()"
        >
          <PhSkipForward :size="17" weight="fill" />
        </button>
        <button
          class="icon-btn"
          :class="{ on: player.playMode === 'one' }"
          type="button"
          title="单曲循环"
          aria-label="单曲循环"
          :aria-pressed="player.playMode === 'one'"
          @click="player.toggleRepeatOne()"
        >
          <PhRepeatOnce :size="16" />
        </button>
      </div>

      <div class="np-progress">
        <span class="np-time">{{ formatClock(displayTime) }}</span>
        <input
          class="slider np-slider"
          type="range"
          min="0"
          :max="totalTime"
          step="0.1"
          :value="displayTime"
          :style="{ '--fill': progressPct }"
          aria-label="播放进度"
          :disabled="!player.hasQueue"
          @input="onProgressInput"
          @change="onProgressCommit"
        />
        <span class="np-time">{{ formatClock(totalTime) }}</span>
      </div>
    </div>

    <div class="np-extra">
      <span class="np-queue-count">{{ player.hasQueue ? `${player.currentIndex + 1} / ${player.queue.length}` : '' }}</span>
      <button
        class="quality-pill"
        :class="{ high: player.quality === 320 }"
        type="button"
        :title="player.quality === 320 ? '当前：高品 320kbps，点击切换标准' : '当前：标准 128kbps，点击切换高品'"
        :aria-label="player.quality === 320 ? '音质：高品 320kbps，点击切换标准' : '音质：标准 128kbps，点击切换高品'"
        @click="player.toggleQuality()"
      >
        {{ player.quality === 320 ? '高品' : '标准' }}
      </button>
      <button
        class="icon-btn"
        :class="{ on: lyricsOpen }"
        type="button"
        title="歌词"
        aria-label="歌词"
        :aria-expanded="lyricsOpen"
        :disabled="!player.hasQueue"
        @click="openLyrics"
      >
        <PhTextAa :size="16" />
      </button>
      <button
        class="icon-btn"
        :class="{ on: queueOpen }"
        type="button"
        title="待播清单"
        aria-label="待播清单"
        :aria-expanded="queueOpen"
        @click="openQueue"
      >
        <PhQueue :size="17" />
      </button>
      <div class="volume">
        <button
          class="icon-btn"
          type="button"
          :title="player.muted ? '取消静音' : '静音'"
          :aria-label="player.muted ? '取消静音' : '静音'"
          @click="player.toggleMute()"
        >
          <component :is="volumeIcon" :size="16" />
        </button>
        <input
          class="slider volume-slider"
          type="range"
          min="0"
          max="100"
          step="1"
          :value="player.muted ? 0 : Math.round(player.volume * 100)"
          :style="{ '--fill': volumePct }"
          aria-label="音量"
          @input="onVolumeInput"
        />
      </div>
    </div>

    <Transition name="queue">
      <div v-if="queueOpen" class="queue-layer">
        <button class="queue-scrim" type="button" aria-label="关闭待播清单" @click="queueOpen = false" />
        <section
          ref="queuePanel"
          class="queue-panel"
          role="dialog"
          aria-label="待播清单"
          tabindex="-1"
        >
          <header class="queue-head">
            <div>
              <h2>待播清单</h2>
              <p>{{ player.hasQueue ? `${player.queue.length} 首歌曲` : '暂无歌曲' }}</p>
            </div>
            <button class="icon-btn" type="button" title="关闭" aria-label="关闭" @click="queueOpen = false">
              <PhX :size="15" />
            </button>
          </header>
          <div v-if="!player.hasQueue" class="queue-empty">从首页或搜索中挑一首歌开始播放</div>
          <div v-else class="queue-list">
            <button
              v-for="(s, i) in player.queue"
              :key="(s.hash || '') + '-' + i"
              class="queue-item"
              :class="{ active: i === player.currentIndex }"
              type="button"
              @click="playFromQueue(i)"
            >
              <CoverArt class="queue-cover" :src="songCover(s)" :alt="songTitle(s)" :icon-size="12" />
              <span class="queue-text">
                <span class="queue-title">{{ songTitle(s) }}</span>
                <span class="queue-artist">{{ songArtist(s) }}</span>
              </span>
              <span v-if="i === player.currentIndex" class="queue-badge">播放中</span>
            </button>
          </div>
        </section>
      </div>
    </Transition>

    <Transition name="queue">
      <div v-if="lyricsOpen" class="queue-layer">
        <button class="queue-scrim" type="button" aria-label="关闭歌词" @click="lyricsOpen = false" />
        <section
          ref="lyricsPanel"
          class="queue-panel lyrics-panel"
          role="dialog"
          aria-label="歌词"
          tabindex="-1"
        >
          <header class="queue-head">
            <div>
              <h2>歌词</h2>
              <p class="lyrics-sub">
                {{ player.hasQueue ? `${player.title} · ${player.artist}` : '暂无播放' }}
              </p>
            </div>
            <button class="icon-btn" type="button" title="关闭" aria-label="关闭" @click="lyricsOpen = false">
              <PhX :size="15" />
            </button>
          </header>
          <div ref="lyricViewport" class="lyrics-viewport">
            <div v-if="lyricLoading" class="lyrics-empty">歌词加载中…</div>
            <div v-else-if="lyricError" class="lyrics-empty">{{ lyricError }}</div>
            <div v-else-if="!lyricLines.length" class="lyrics-empty">暂无歌词</div>
            <div v-else class="lyrics-lines">
              <p
                v-for="(line, i) in lyricLines"
                :key="`${line.time}-${i}`"
                class="lyrics-line"
                :class="{ active: i === activeLyricIndex }"
                @click="seekLyric(line.time)"
              >
                {{ line.text }}
              </p>
            </div>
          </div>
        </section>
      </div>
    </Transition>
  </footer>
</template>
