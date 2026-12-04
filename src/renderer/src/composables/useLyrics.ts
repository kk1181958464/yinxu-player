import { computed, onBeforeUnmount, ref, watch, type ComputedRef, type Ref } from 'vue'
import { fetchLyricText, songArtist, songTitle, type SongItem } from '../api/kugou'
import { parseLyric, type LyricLine } from '../utils/lyric'

/** 全局共享歌词缓存（PlayerBar 抽屉与 NowPlaying 全屏页共用，避免重复请求） */
const lyricCache = new Map<string, LyricLine[]>()
const MAX_CACHE = 80

export function useLyrics(
  song: Ref<SongItem | null>,
  currentTime: Ref<number>,
  enabled?: Ref<boolean>
): {
  lyricLines: Ref<LyricLine[]>
  lyricLoading: Ref<boolean>
  lyricError: Ref<string>
  activeLyricIndex: ComputedRef<number>
} {
  const lyricLines = ref<LyricLine[]>([])
  const lyricLoading = ref(false)
  const lyricError = ref('')
  let epoch = 0

  const activeLyricIndex = computed(() => {
    const now = currentTime.value + 0.25
    let index = -1
    for (let i = 0; i < lyricLines.value.length; i += 1) {
      if (lyricLines.value[i].time <= now) index = i
      else break
    }
    return index
  })

  async function load(): Promise<void> {
    const target = song.value
    if ((enabled && !enabled.value) || !target) {
      epoch += 1
      lyricLines.value = []
      lyricLoading.value = false
      lyricError.value = ''
      return
    }

    const cacheKey = target.hash || `${songTitle(target)}::${songArtist(target)}`
    const cached = lyricCache.get(cacheKey)
    if (cached) {
      lyricLines.value = cached
      lyricLoading.value = false
      lyricError.value = ''
      return
    }

    const myEpoch = ++epoch
    lyricLoading.value = true
    lyricError.value = ''
    lyricLines.value = []
    try {
      const raw = await fetchLyricText(target)
      if (myEpoch !== epoch) return
      const lines = parseLyric(raw)
      lyricCache.set(cacheKey, lines)
      if (lyricCache.size > MAX_CACHE) {
        const firstKey = lyricCache.keys().next().value
        if (firstKey) lyricCache.delete(firstKey)
      }
      lyricLines.value = lines
    } catch {
      if (myEpoch !== epoch) return
      lyricLines.value = []
      lyricError.value = '歌词加载失败'
    } finally {
      if (myEpoch === epoch) lyricLoading.value = false
    }
  }

  watch(
    [() => (enabled ? enabled.value : true), () => song.value?.hash],
    () => {
      void load()
    },
    { immediate: true }
  )

  onBeforeUnmount(() => {
    epoch += 1
  })

  return {
    lyricLines,
    lyricLoading,
    lyricError,
    activeLyricIndex
  }
}
