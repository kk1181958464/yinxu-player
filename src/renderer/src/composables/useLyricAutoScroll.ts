import { onBeforeUnmount, watch, type Ref } from 'vue'

/** 用户手动滚动歌词后，暂停自动跟随的时长 */
const USER_SCROLL_HOLD_MS = 3000

const reducedMotion = (): boolean =>
  typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches

/**
 * 把当前歌词行滚到视口中间。用户滚轮/拖动后暂停跟随一会儿，点击歌词行会立即恢复；
 * 首次进入详情页、歌词刚加载完成、切换歌曲或从隐藏变为可见时直接定位，不做从头滚动动画。
 */
export function useLyricAutoScroll(
  container: Ref<HTMLElement | null>,
  lineSelector: string,
  activeIndex: Ref<number>,
  visible: () => boolean = () => true,
  resetKey?: () => unknown
): void {
  let holdUntil = 0
  let needsInstantSnap = true

  const hold = (): void => {
    holdUntil = Date.now() + USER_SCROLL_HOLD_MS
  }
  const release = (): void => {
    holdUntil = 0
  }

  function center(smooth: boolean): boolean {
    if (!visible() || activeIndex.value < 0) return false
    const box = container.value
    if (!box || box.clientHeight === 0) return false
    const line = box.querySelectorAll<HTMLElement>(lineSelector)[activeIndex.value]
    if (!line) return false
    const boxRect = box.getBoundingClientRect()
    const lineRect = line.getBoundingClientRect()
    // 用 rect 高度而不是 clientHeight：非当前行带 scale，视觉中心才准确
    const top = Math.max(
      0,
      box.scrollTop + (lineRect.top - boxRect.top) - box.clientHeight / 2 + lineRect.height / 2
    )
    if (smooth && !reducedMotion()) {
      box.scrollTo({ top, behavior: 'smooth' })
    } else {
      box.scrollTop = top
    }
    return true
  }

  function snapIfReady(): void {
    if (center(false)) {
      needsInstantSnap = false
    }
  }

  watch(
    container,
    (el, old) => {
      old?.removeEventListener('wheel', hold)
      old?.removeEventListener('touchmove', hold)
      old?.removeEventListener('click', release)
      el?.addEventListener('wheel', hold, { passive: true })
      el?.addEventListener('touchmove', hold, { passive: true })
      el?.addEventListener('click', release)

      needsInstantSnap = true
      if (el) {
        release()
        snapIfReady()
      }
    },
    { flush: 'post', immediate: true }
  )

  watch(
    activeIndex,
    (next, prev) => {
      if (next < 0) {
        needsInstantSnap = true
        return
      }
      if (needsInstantSnap || (prev !== undefined && prev < 0)) {
        release()
        snapIfReady()
        return
      }
      if (Date.now() < holdUntil) return
      center(true)
    },
    { flush: 'post' }
  )

  watch(
    visible,
    (shown) => {
      needsInstantSnap = true
      if (!shown) return
      release()
      snapIfReady()
    },
    { flush: 'post' }
  )

  if (resetKey) {
    watch(
      resetKey,
      () => {
        needsInstantSnap = true
        release()
        if (activeIndex.value < 0 && container.value) {
          container.value.scrollTop = 0
          return
        }
        snapIfReady()
      },
      { flush: 'post' }
    )
  }

  onBeforeUnmount(() => {
    const el = container.value
    el?.removeEventListener('wheel', hold)
    el?.removeEventListener('touchmove', hold)
    el?.removeEventListener('click', release)
  })
}
