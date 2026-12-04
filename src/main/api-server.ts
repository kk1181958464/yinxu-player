import { join } from 'path'
import { app } from 'electron'
import http from 'http'
import net from 'net'
import { existsSync } from 'fs'

const DEFAULT_API_PORT = Number(process.env.KUGOU_API_PORT || 3678)
let activeApiPort = DEFAULT_API_PORT

export function getApiPort(): number {
  return activeApiPort
}

interface ApiService {
  service?: {
    close: (callback?: (err?: Error) => void) => void
    closeAllConnections?: () => void
  }
}

let inProcessService: ApiService | null = null

function serverRoot(): string {
  const candidates = [
    ...(app.isPackaged ? [join(process.resourcesPath, 'server')] : []),
    join(app.getAppPath(), 'server'),
    join(app.getAppPath(), '..', 'server'),
    join(__dirname, '../../server'),
    join(process.cwd(), 'server')
  ]
  for (const p of candidates) {
    if (existsSync(join(p, 'app.js'))) return p
  }
  return candidates[0]
}

/** 探测指定端口是否已运行 KuGouMusicApi；返回 'kugou' | 'occupied' | 'free' */
function probePort(port: number): Promise<'kugou' | 'occupied' | 'free'> {
  return new Promise((resolve) => {
    const req = http.get(`http://127.0.0.1:${port}/`, (res) => {
      let body = ''
      res.setEncoding('utf8')
      res.on('data', (chunk) => {
        if (body.length < 2048) body += chunk
      })
      res.on('end', () => {
        const poweredBy = String(res.headers['x-powered-by'] || '')
        const looksLikeKugou =
          /kugou|酷狗|KuGouMusic/i.test(body) ||
          (poweredBy.toLowerCase().includes('express') && res.statusCode === 200)
        resolve(looksLikeKugou ? 'kugou' : 'occupied')
      })
    })
    req.on('error', (err: NodeJS.ErrnoException) => {
      if (err.code === 'ECONNREFUSED') resolve('free')
      else resolve('occupied')
    })
    req.setTimeout(800, () => {
      req.destroy()
      resolve('occupied')
    })
  })
}

function findFreePort(): Promise<number> {
  return new Promise((resolve, reject) => {
    const srv = net.createServer()
    srv.unref()
    srv.on('error', reject)
    srv.listen(0, '127.0.0.1', () => {
      const addr = srv.address()
      const port = typeof addr === 'object' && addr ? addr.port : 0
      srv.close(() => {
        if (port > 0) resolve(port)
        else reject(new Error('无法分配可用本地端口'))
      })
    })
  })
}

function waitForPort(port: number, timeoutMs = 20000): Promise<void> {
  const start = Date.now()
  return new Promise((resolve, reject) => {
    const tryOnce = () => {
      const req = http.get(`http://127.0.0.1:${port}/`, (res) => {
        res.resume()
        resolve()
      })
      req.on('error', () => {
        if (Date.now() - start > timeoutMs) {
          reject(new Error(`API 未在 ${timeoutMs}ms 内启动 (port ${port})`))
        } else {
          setTimeout(tryOnce, 250)
        }
      })
      req.setTimeout(800, () => {
        req.destroy()
      })
    }
    tryOnce()
  })
}

/**
 * 直接在主进程里启动 Express，而不是再 spawn 一个同名的 音序.exe。
 * 这样安装/更新时 NSIS 只会检测到主程序一个进程，不会因为隐藏的
 * API 子进程没有窗口而提示“无法关闭”。
 */
export async function startApiServer(): Promise<void> {
  if (inProcessService) return

  const cwd = serverRoot()
  const entry = join(cwd, 'server.js')
  console.log('[api-server] root =', cwd)

  let targetPort = DEFAULT_API_PORT
  const status = await probePort(targetPort)
  if (status === 'kugou') {
    activeApiPort = targetPort
    console.log(`[api-server] 已有 KuGouMusicApi 服务 (port ${targetPort})，直接复用`)
    return
  }
  if (status === 'occupied') {
    targetPort = await findFreePort()
    console.warn(`[api-server] 默认端口 ${DEFAULT_API_PORT} 被其他程序占用，改用端口 ${targetPort}`)
  }

  if (!existsSync(entry)) {
    throw new Error(`找不到 API 入口: ${entry}`)
  }

  activeApiPort = targetPort
  process.env.PORT = String(targetPort)
  process.env.HOST = '127.0.0.1'
  process.env.platform = process.env.platform || 'lite'

  // eslint-disable-next-line @typescript-eslint/no-var-requires
  const serverModule = require(entry) as {
    startService: () => Promise<ApiService>
  }
  inProcessService = await serverModule.startService()
  await waitForPort(targetPort)
}

export function stopApiServer(): void {
  const service = inProcessService?.service
  inProcessService = null
  if (!service) return
  try {
    service.close()
    service.closeAllConnections?.()
  } catch {
    // ignore
  }
}
