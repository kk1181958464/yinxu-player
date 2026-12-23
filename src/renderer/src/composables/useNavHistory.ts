import { computed, ref } from 'vue'
import { useRouter, type Router } from 'vue-router'

const stack = ref<string[]>([])
const index = ref(-1)
let suppress = false
let boundRouter: Router | null = null

function ensureBound(router: Router): void {
  if (boundRouter === router) return
  boundRouter = router
  stack.value = [router.currentRoute.value.fullPath]
  index.value = 0
  router.afterEach((to) => {
    if (suppress) {
      suppress = false
      return
    }
    if (to.fullPath === stack.value[index.value]) return
    stack.value = stack.value.slice(0, index.value + 1)
    stack.value.push(to.fullPath)
    index.value = stack.value.length - 1
  })
}

/** 应用内前进/后退历史（顶部导航栏、播放条切换与移动端返回共用，避免历史栈错位） */
export function useNavHistory() {
  const router = useRouter()
  ensureBound(router)

  const canGoBack = computed(() => index.value > 0)
  const canGoForward = computed(() => index.value < stack.value.length - 1)

  function go(offset: number): boolean {
    const next = index.value + offset
    if (next < 0 || next >= stack.value.length) return false
    index.value = next
    suppress = true
    void router.push(stack.value[next])
    return true
  }

  function back(): boolean {
    return go(-1)
  }

  function forward(): boolean {
    return go(1)
  }

  return { canGoBack, canGoForward, back, forward }
}
