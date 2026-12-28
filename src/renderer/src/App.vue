<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { RouterView, useRoute, useRouter } from 'vue-router'
import { PhWarningCircle, PhX } from '@phosphor-icons/vue'
import TitleBar from './components/TitleBar.vue'
import Sidebar from './components/Sidebar.vue'
import PlayerBar from './components/PlayerBar.vue'
import MobileTopBar from './components/MobileTopBar.vue'
import MobilePlayerBar from './components/MobilePlayerBar.vue'
import MobileTabBar from './components/MobileTabBar.vue'
import MvPlayer from './components/MvPlayer.vue'
import UpdatePanel from './components/UpdatePanel.vue'
import Login from './views/Login.vue'
import { useAppStore } from './stores/app'
import { useMvStore } from './stores/mv'
import { usePlayerStore } from './stores/player'
import { useVipStore } from './stores/vip'
import { isCapacitorNative, isDesktopShell } from './utils/platform'
import brandMark from './assets/brand-mark.png'

const app = useAppStore()
const mv = useMvStore()
const player = usePlayerStore()
const vip = useVipStore()
const route = useRoute()
const router = useRouter()

const shell = ref<HTMLElement | null>(null)
const desktop = isDesktopShell()
let backHandler: { remove: () => void } | null = null
const scrollMemory = new Map<string, number>()
let scrollTimer: ReturnType<typeof setTimeout> | null = null

watch(
  () => route.fullPath,
  (to, from) => {
    const content = shell.value?.querySelector<HTMLElement>('.content')
    if (!content) return
    if (from) scrollMemory.set(from, content.scrollTop)
    const target = scrollMemory.get(to) ?? 0
    if (scrollTimer) clearTimeout(scrollTimer)
    // 等 out-in 页面切换完成后再恢复列表页原来的滚动位置。
    scrollTimer = setTimeout(() => {
      shell.value?.querySelector<HTMLElement>('.content')?.scrollTo({ top: target })
      scrollTimer = null
    }, 180)
  },
  { flush: 'pre' }
)

watch(
  () => app.loggedIn,
  (loggedIn) => {
    if (!loggedIn) {
      player.stop()
      vip.resetOnLogout()
      return
    }
    void vip.refreshVip()
    vip.scheduleAutoClaim()
  }
)

function isEditableTarget(target: EventTarget | null): boolean {
  const el = target as HTMLElement | null
  if (!el) return false
  const tag = el.tagName
  if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') return true
  return el.isContentEditable
}

function onDesktopKeydown(event: KeyboardEvent): void {
  if (!app.loggedIn || mv.current) return
  const mod = event.ctrlKey || event.metaKey

  if (mod && (event.key === 'f' || event.key === 'F' || event.key === 'k' || event.key === 'K')) {
    event.preventDefault()
    window.dispatchEvent(new CustomEvent('yinxu:focus-search'))
    return
  }

  if (isEditableTarget(event.target)) return

  if (event.code === 'Space' && !mod && !event.altKey) {
    // 焦点停在按钮/链接上时让原生回车/空格行为照常触发，否则控制播放/暂停
    const tag = (event.target as HTMLElement | null)?.tagName
    if (tag === 'BUTTON' || tag === 'A') return
    if (!player.hasQueue) return
    event.preventDefault()
    player.toggle()
    return
  }

  if (mod && event.key === 'ArrowRight') {
    if (!player.hasQueue) return
    event.preventDefault()
    void player.next()
    return
  }
  if (mod && event.key === 'ArrowLeft') {
    if (!player.hasQueue) return
    event.preventDefault()
    void player.prev()
    return
  }
  if (mod && event.key === 'ArrowUp') {
    event.preventDefault()
    player.setVolume(player.volume + 0.05)
    return
  }
  if (mod && event.key === 'ArrowDown') {
    event.preventDefault()
    player.setVolume(player.volume - 0.05)
    return
  }
  if (!mod && !event.altKey && event.key === 'ArrowRight' && player.hasQueue) {
    event.preventDefault()
    const cap = player.duration || player.currentTime + 5
    player.seek(Math.min(cap, player.currentTime + 5))
    return
  }
  if (!mod && !event.altKey && event.key === 'ArrowLeft' && player.hasQueue) {
    event.preventDefault()
    player.seek(Math.max(0, player.currentTime - 5))
    return
  }
  if (!mod && !event.altKey && (event.key === 'm' || event.key === 'M')) {
    event.preventDefault()
    player.toggleMute()
  }
}

function onDesktopMouseClick(event: MouseEvent): void {
  // 仅处理真实鼠标点击（detail > 0），避免按钮/链接/滑块保留焦点导致出现焦点框或拦截空格播放
  if (event.detail <= 0) return
  const target = (event.target as HTMLElement | null)?.closest<HTMLElement>(
    'button, a, [role="button"], input[type="range"]'
  )
  target?.blur()
}

onMounted(async () => {
  void app.bootstrap()
  if (!isCapacitorNative()) {
    window.addEventListener('keydown', onDesktopKeydown)
    window.addEventListener('click', onDesktopMouseClick)
    return
  }
  try {
    const { App: CapApp } = await import('@capacitor/app')
    backHandler = await CapApp.addListener('backButton', () => {
      // 先让播放弹层等组件处理返回；没人处理时再按页面层级返回
      const handled = !window.dispatchEvent(
        new CustomEvent('dsh:back', { cancelable: true })
      )
      if (handled) return
      if (route.name === 'playlist') {
        void router.push({ name: 'library' })
        return
      }
      if (route.name && route.name !== 'home') {
        void router.push({ name: 'home' })
        return
      }
      void CapApp.exitApp()
    })
  } catch (e) {
    console.warn('[native] backButton listener skipped', e)
  }
})

onBeforeUnmount(() => {
  window.removeEventListener('keydown', onDesktopKeydown)
  window.removeEventListener('click', onDesktopMouseClick)
  backHandler?.remove()
  backHandler = null
})

</script>

<template>
  <div v-if="!app.ready" class="boot-screen">
    <div class="boot-mark" aria-hidden="true"><img :src="brandMark" alt="" /></div>
    <p class="boot-title">音序</p>
    <div class="boot-bar" aria-label="正在启动"><span /></div>
  </div>

  <div v-else-if="!app.apiReady" class="boot-screen boot-screen-error">
    <PhWarningCircle :size="34" />
    <h1>音乐服务未连接</h1>
    <p>{{ app.bootError }}</p>
    <button class="btn btn-primary" type="button" @click="app.retryBootstrap()">重新连接</button>
  </div>

  <Login v-else-if="!app.loggedIn" />

  <div v-else ref="shell" class="app-shell" :class="{ 'app-shell-desktop': desktop }">
    <TitleBar />
    <MobileTopBar />
    <Sidebar />
    <main class="content">
      <RouterView v-slot="{ Component }">
        <Transition name="page" mode="out-in">
          <KeepAlive
            :include="['Home', 'Search', 'Playlist', 'Library', 'Vip']"
            :max="12"
          >
            <component :is="Component" :key="route.path" />
          </KeepAlive>
        </Transition>
      </RouterView>
    </main>
    <PlayerBar />
    <MobilePlayerBar v-if="player.hasQueue" />
    <MobileTabBar />
    <MvPlayer />
    <UpdatePanel />
    <div v-if="vip.toast" class="app-toast" :class="'app-toast-' + vip.toast.level" role="status">
      <p>{{ vip.toast.text }}</p>
      <button class="icon-btn" type="button" aria-label="关闭提示" @click="vip.dismissToast()">
        <PhX :size="14" />
      </button>
    </div>
  </div>
</template>