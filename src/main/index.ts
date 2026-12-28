import { app, BrowserWindow, Menu, Tray, nativeImage, shell, ipcMain, net, screen } from 'electron'
import { dirname, join } from 'path'
import * as fs from 'fs'
import { createWriteStream, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'fs'
import { spawn } from 'child_process'
import AdmZip from 'adm-zip'
import { startApiServer, stopApiServer, getApiPort } from './api-server'

/**
 * Electron 会把默认 fs 对 *.asar 路径的读写拦截为虚拟归档（解压 app.asar 会报 Invalid package）。
 * 解压、校验与清理包含 .asar 的更新目录时，必须使用 Electron 内置的 original-fs。
 */
function getRawFs(): typeof fs {
  try {
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    return require('original-fs') as typeof fs
  } catch {
    return fs
  }
}

process.env.ELECTRON_DISABLE_SECURITY_WARNINGS = 'true'

let mainWindow: BrowserWindow | null = null
let tray: Tray | null = null
let isQuitting = false

interface WindowState {
  x?: number
  y?: number
  width: number
  height: number
  maximized?: boolean
}

interface TrayPlaybackState {
  title: string
  artist: string
  playing: boolean
  hasQueue: boolean
}

let trayPlayback: TrayPlaybackState = {
  title: '',
  artist: '',
  playing: false,
  hasQueue: false
}

let windowStateTimer: ReturnType<typeof setTimeout> | null = null

function windowStatePath(): string {
  return join(app.getPath('userData'), 'window-state.json')
}

function loadWindowState(): WindowState {
  const fallback: WindowState = { width: 1280, height: 800, maximized: false }
  try {
    const file = windowStatePath()
    if (!existsSync(file)) return fallback
    const parsed = JSON.parse(readFileSync(file, 'utf8')) as Partial<WindowState>
    const width = Math.max(960, Number(parsed.width) || fallback.width)
    const height = Math.max(640, Number(parsed.height) || fallback.height)
    const maximized = Boolean(parsed.maximized)
    const x = typeof parsed.x === 'number' && Number.isFinite(parsed.x) ? parsed.x : undefined
    const y = typeof parsed.y === 'number' && Number.isFinite(parsed.y) ? parsed.y : undefined

    if (x !== undefined && y !== undefined) {
      // 确保恢复的位置仍在当前可见显示器工作区内（避免拔掉副屏后窗口跑到屏幕外）
      const visible = screen.getAllDisplays().some((d) => {
        const wa = d.workArea
        return x + 120 > wa.x && x < wa.x + wa.width - 120 && y + 60 > wa.y && y < wa.y + wa.height - 60
      })
      if (visible) return { x, y, width, height, maximized }
    }
    return { width, height, maximized }
  } catch {
    return fallback
  }
}

function saveWindowState(): void {
  if (!mainWindow || mainWindow.isDestroyed()) return
  try {
    const maximized = mainWindow.isMaximized()
    const bounds = maximized ? mainWindow.getNormalBounds() : mainWindow.getBounds()
    const payload: WindowState = {
      x: bounds.x,
      y: bounds.y,
      width: Math.max(960, bounds.width),
      height: Math.max(640, bounds.height),
      maximized
    }
    writeFileSync(windowStatePath(), JSON.stringify(payload), 'utf8')
  } catch {
    // ignore
  }
}

function scheduleSaveWindowState(): void {
  if (windowStateTimer) clearTimeout(windowStateTimer)
  windowStateTimer = setTimeout(() => {
    windowStateTimer = null
    saveWindowState()
  }, 400)
}

function resourcePath(name: string): string {
  return app.isPackaged
    ? join(process.resourcesPath, 'resources', name)
    : join(__dirname, '../../resources', name)
}

function showMainWindow(): void {
  if (!mainWindow || mainWindow.isDestroyed()) {
    createWindow()
    return
  }
  if (mainWindow.isMinimized()) mainWindow.restore()
  mainWindow.show()
  mainWindow.focus()
}

function sendTrayControl(action: 'toggle' | 'prev' | 'next'): void {
  if (!mainWindow || mainWindow.isDestroyed()) return
  mainWindow.webContents.send('tray-control', action)
}

function refreshTrayMenu(): void {
  if (!tray) return
  const labelTitle = trayPlayback.title
    ? trayPlayback.artist
      ? `${trayPlayback.title} - ${trayPlayback.artist}`
      : trayPlayback.title
    : ''
  tray.setToolTip(labelTitle ? `音序 · ${labelTitle}` : '音序')

  const items: Electron.MenuItemConstructorOptions[] = []
  if (trayPlayback.hasQueue && labelTitle) {
    items.push(
      { label: labelTitle.length > 36 ? `${labelTitle.slice(0, 35)}…` : labelTitle, enabled: false },
      { label: trayPlayback.playing ? '暂停' : '播放', click: () => sendTrayControl('toggle') },
      { label: '上一首', click: () => sendTrayControl('prev') },
      { label: '下一首', click: () => sendTrayControl('next') },
      { type: 'separator' }
    )
  }
  items.push(
    { label: '显示音序', click: showMainWindow },
    { type: 'separator' },
    {
      label: '退出音序',
      click: () => {
        isQuitting = true
        app.quit()
      }
    }
  )
  tray.setContextMenu(Menu.buildFromTemplate(items))
}

function createTray(): void {
  if (tray) return
  try {
    const image = nativeImage.createFromPath(resourcePath('tray.png'))
    if (image.isEmpty()) return
    tray = new Tray(image.resize({ width: 32, height: 32 }))
    refreshTrayMenu()
    tray.on('click', showMainWindow)
    tray.on('double-click', showMainWindow)
  } catch (err) {
    console.warn('[main] tray unavailable:', err)
  }
}

function createWindow(): void {
  const saved = loadWindowState()
  mainWindow = new BrowserWindow({
    x: saved.x,
    y: saved.y,
    width: saved.width,
    height: saved.height,
    minWidth: 960,
    minHeight: 640,
    show: false,
    frame: false,
    title: '音序',
    icon: resourcePath('icon.png'),
    backgroundColor: '#0a0a0c',
    autoHideMenuBar: true,
    webPreferences: {
      preload: join(__dirname, '../preload/index.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false
    }
  })

  if (saved.maximized) {
    mainWindow.maximize()
  }

  mainWindow.on('ready-to-show', () => {
    mainWindow?.show()
    // 先把窗口画出来，再启动本地 API；渲染端会短暂重试等待 API 就绪。
    setTimeout(ensureApiServer, 80)
  })

  mainWindow.on('resize', scheduleSaveWindowState)
  mainWindow.on('move', scheduleSaveWindowState)
  mainWindow.on('maximize', () => {
    scheduleSaveWindowState()
    mainWindow?.webContents.send('window-maximized', true)
  })
  mainWindow.on('unmaximize', () => {
    scheduleSaveWindowState()
    mainWindow?.webContents.send('window-maximized', false)
  })

  mainWindow.on('close', (event) => {
    saveWindowState()
    // 点击右上角关闭时最小化到系统托盘，保持后台听歌；仅在托盘退出/更新重启时真正退出
    if (!isQuitting && tray) {
      event.preventDefault()
      mainWindow?.hide()
    }
  })

  mainWindow.on('closed', () => {
    mainWindow = null
  })

  mainWindow.webContents.setWindowOpenHandler((details) => {
    shell.openExternal(details.url)
    return { action: 'deny' }
  })

  if (process.env.ELECTRON_RENDERER_URL) {
    mainWindow.loadURL(process.env.ELECTRON_RENDERER_URL)
  } else {
    mainWindow.loadFile(join(__dirname, '../renderer/index.html'))
  }
}

let apiStartRequested = false

function ensureApiServer(): void {
  if (apiStartRequested) return
  apiStartRequested = true
  void startApiServer()
    .then(() => console.log(`[main] KuGouMusicApi @ http://127.0.0.1:${getApiPort()}`))
    .catch((err) => console.error('[main] API server failed to start:', err))
}

let updaterStarted = false

const UPDATE_API =
  'https://api.github.com/repos/kk1181958464/yinxu-player/releases/latest'
const UPDATE_UA = 'Yinxu-Windows-Updater'

interface ZippedUpdate {
  version: string
  url: string
  kind: 'app' | 'win'
  zipPath?: string
}

let pendingUpdate: ZippedUpdate | null = null
let inFlightCheck: Promise<{ ok: boolean }> | null = null

function sendUpdaterStatus(payload: Record<string, unknown>): void {
  if (!mainWindow || mainWindow.isDestroyed()) return
  mainWindow.webContents.send('updater-status', payload)
}

function parseVersion(value: string): number[] {
  return String(value)
    .replace(/^v/i, '')
    .split(/[.+-]/)
    .map((part) => Number(part.replace(/\D/g, '')) || 0)
}

function compareVersions(a: string, b: string): number {
  const left = parseVersion(a)
  const right = parseVersion(b)
  for (let i = 0; i < Math.max(left.length, right.length); i += 1) {
    const diff = (left[i] || 0) - (right[i] || 0)
    if (diff !== 0) return diff
  }
  return 0
}

function requestJson(url: string): Promise<Record<string, unknown>> {
  return net
    .fetch(url, { headers: { 'User-Agent': UPDATE_UA, Accept: 'application/vnd.github+json' } })
    .then(async (response) => {
      if (!response.ok) throw new Error(`GitHub 返回 ${response.status}`)
      return (await response.json()) as Record<string, unknown>
    })
}

function extractTagFromText(value: string): string {
  const match = value.match(/\/releases\/(?:tag|expanded_assets)\/([^"'?#\s<>]+)/)
  return match ? decodeURIComponent(match[1]) : ''
}

async function resolveLatestTag(): Promise<string> {
  // 1) 手动拦截 302 直接读 Location 头，避开 Electron net.fetch 重定向后 response.url 为空的问题
  try {
    const res = await net.fetch('https://github.com/kk1181958464/yinxu-player/releases/latest', {
      redirect: 'manual',
      headers: { 'User-Agent': UPDATE_UA }
    })
    const location = res.headers.get('location') || ''
    const fromLoc = extractTagFromText(location)
    if (fromLoc) return fromLoc
  } catch {
    /* fall through */
  }

  // 2) 回退：跟随重定向并从 response.url 或 HTML 正文提取 tag
  const latest = await net.fetch('https://github.com/kk1181958464/yinxu-player/releases/latest', {
    headers: { 'User-Agent': UPDATE_UA }
  })
  if (!latest.ok) throw new Error(`GitHub 返回 ${latest.status}`)
  const fromUrl = extractTagFromText(latest.url || '')
  if (fromUrl) return fromUrl
  const html = await latest.text()
  return extractTagFromText(html)
}

async function findLatestUpdateFromYml(): Promise<ZippedUpdate | null> {
  const res = await net.fetch(
    'https://github.com/kk1181958464/yinxu-player/releases/latest/download/latest.yml',
    { headers: { 'User-Agent': UPDATE_UA } }
  )
  if (!res.ok) return null
  const text = await res.text()
  const match = text.match(/^version:\s*v?(\d+(?:\.\d+)+)/m)
  if (!match) return null
  const version = match[1]
  return {
    version,
    url: `https://github.com/kk1181958464/yinxu-player/releases/latest/download/Yinxu-${version}-app.zip`,
    kind: 'app'
  }
}

async function findLatestUpdateFromHtml(): Promise<ZippedUpdate> {
  const tag = await resolveLatestTag()
  if (tag) {
    const assets = await net.fetch(
      `https://github.com/kk1181958464/yinxu-player/releases/expanded_assets/${encodeURIComponent(tag)}`,
      { headers: { 'User-Agent': UPDATE_UA } }
    )
    if (assets.ok) {
      const html = await assets.text()
      const pattern =
        /href="([^"]*\/releases\/download\/[^"]*?Yinxu-(\d+(?:\.\d+)+)-(app|win)\.zip[^"]*)"/g
      let fullPackage: ZippedUpdate | null = null
      for (const match of html.matchAll(pattern)) {
        const href = match[1].replace(/&amp;/g, '&')
        const version = match[2]
        const kind = match[3].toLowerCase() === 'app' ? 'app' : 'win'
        const url = new URL(href, 'https://github.com').toString()
        const candidate: ZippedUpdate = { version, url, kind }
        if (kind === 'app') return candidate
        fullPackage = candidate
      }
      if (fullPackage) return fullPackage
    }
  }

  // 终极兜底：直接读 releases/latest/download/latest.yml
  const fromYml = await findLatestUpdateFromYml()
  if (fromYml) return fromYml

  throw new Error('最新版本没有找到 Windows 更新包')
}

async function findLatestUpdate(): Promise<ZippedUpdate | null> {
  // 优先走 releases/latest 302 + expanded_assets，不受 GitHub API 60 次/小时限流影响
  try {
    return await findLatestUpdateFromHtml()
  } catch {
    /* 回退 GitHub REST API */
  }
  const release = await requestJson(UPDATE_API)
  const assets = Array.isArray(release.assets)
    ? (release.assets as Array<Record<string, unknown>>)
    : []
  let fullPackage: ZippedUpdate | null = null
  for (const asset of assets) {
    const name = String(asset.name || '')
    const match = name.match(/^Yinxu-(\d+(?:\.\d+)+)-(app|win)\.zip$/i)
    if (!match) continue
    const url = String(asset.browser_download_url || '')
    if (!url) continue
    const candidate: ZippedUpdate = {
      version: match[1],
      url,
      kind: match[2].toLowerCase() === 'app' ? 'app' : 'win'
    }
    // app.zip 只包含 app.asar，体积约为完整包的四分之一，优先下载。
    if (candidate.kind === 'app') return candidate
    fullPackage = candidate
  }
  return fullPackage
}

async function checkForUpdates(): Promise<{ ok: boolean }> {
  if (inFlightCheck) return inFlightCheck
  inFlightCheck = (async () => {
    sendUpdaterStatus({ state: 'checking' })
    const latest = await findLatestUpdate()
    if (!latest) {
      sendUpdaterStatus({ state: 'not-available', version: app.getVersion() })
      return { ok: true }
    }
    pendingUpdate = latest
    if (compareVersions(latest.version, app.getVersion()) > 0) {
      sendUpdaterStatus({ state: 'available', version: latest.version })
    } else {
      sendUpdaterStatus({ state: 'not-available', version: latest.version })
    }
    return { ok: true }
  })().finally(() => {
    inFlightCheck = null
  })
  return inFlightCheck
}

async function downloadUpdate(): Promise<void> {
  if (!pendingUpdate) throw new Error('请先检查更新')
  const dir = join(app.getPath('temp'), 'yinxu-update')
  mkdirSync(dir, { recursive: true })
  const zipPath = join(dir, `Yinxu-${pendingUpdate.version}-${pendingUpdate.kind}.zip`)
  if (existsSync(zipPath)) rmSync(zipPath, { force: true })

  sendUpdaterStatus({ state: 'downloading', percent: 0 })
  let lastError: unknown = null
  for (let attempt = 0; attempt < 3; attempt += 1) {
    try {
      if (existsSync(zipPath)) rmSync(zipPath, { force: true })
      const response = await net.fetch(pendingUpdate.url, {
        headers: { 'User-Agent': UPDATE_UA }
      })
      if (!response.ok) throw new Error(`下载更新失败（HTTP ${response.status}）`)
      const total = Number(response.headers.get('content-length') || 0)
      let received = 0
      let lastPercent = -1
      const output = createWriteStream(zipPath)
      const reader = response.body?.getReader()
      if (!reader) throw new Error('无法读取更新包')
      while (true) {
        const { done, value } = await reader.read()
        if (done) break
        const chunk = Buffer.from(value)
        received += chunk.length
        output.write(chunk)
        if (total > 0) {
          const percent = Math.min(100, Math.round((received / total) * 100))
          if (percent !== lastPercent) {
            lastPercent = percent
            sendUpdaterStatus({ state: 'downloading', percent })
          }
        }
      }
      await new Promise<void>((resolve, reject) => {
        output.end(() => resolve())
        output.on('error', reject)
      })
      if (!existsSync(zipPath) || received <= 0) throw new Error('更新包下载失败')
      pendingUpdate.zipPath = zipPath
      sendUpdaterStatus({ state: 'downloaded', version: pendingUpdate.version })
      return
    } catch (error) {
      lastError = error
      if (attempt < 2) {
        await new Promise((resolve) => setTimeout(resolve, 800))
      }
    }
  }
  throw lastError instanceof Error ? lastError : new Error('下载更新失败')
}

function powerShellQuote(value: string): string {
  return value.replace(/'/g, "''")
}

function extractZip(zipPath: string, destination: string): void {
  const rawFs = getRawFs()
  const zip = new AdmZip(zipPath)
  for (const entry of zip.getEntries()) {
    if (entry.isDirectory) continue
    const relative = entry.entryName.replace(/\\/g, '/')
    if (relative.startsWith('/') || relative.split('/').includes('..')) continue
    const target = join(destination, relative)
    rawFs.mkdirSync(dirname(target), { recursive: true })
    rawFs.writeFileSync(target, entry.getData())
  }
}

function installUpdate(): void {
  if (!pendingUpdate?.zipPath) throw new Error('更新包尚未下载完成')
  const rawFs = getRawFs()
  const version = pendingUpdate.version
  const updateRoot = join(app.getPath('temp'), 'yinxu-update')
  const unpackDir = join(updateRoot, `unpacked-${version}`)
  if (rawFs.existsSync(unpackDir)) rawFs.rmSync(unpackDir, { recursive: true, force: true })
  rawFs.mkdirSync(unpackDir, { recursive: true })
  extractZip(pendingUpdate.zipPath, unpackDir)

  const appAsar = join(unpackDir, 'app.asar')
  const fullExe = join(unpackDir, '音序.exe')
  const installDir = dirname(app.getPath('exe'))
  const exe = powerShellQuote(join(installDir, '音序.exe'))
  const pid = process.pid
  let copyCommand: string

  if (rawFs.existsSync(appAsar) && rawFs.statSync(appAsar).size > 0) {
    // 轻量更新包只替换 app.asar，避免每次下载整个 Electron 运行时。
    const source = powerShellQuote(appAsar)
    const destination = powerShellQuote(join(installDir, 'resources', 'app.asar'))
    copyCommand = `Copy-Item -Path '${source}' -Destination '${destination}' -Force -ErrorAction Stop`
  } else if (rawFs.existsSync(fullExe)) {
    const source = powerShellQuote(unpackDir)
    const destination = powerShellQuote(installDir)
    copyCommand = `Copy-Item -Path (Join-Path '${source}' '*') -Destination '${destination}' -Recurse -Force -ErrorAction Stop`
  } else {
    throw new Error('更新包内容不完整')
  }

  const cleanupDir = powerShellQuote(unpackDir)
  const cleanupZip = powerShellQuote(pendingUpdate.zipPath)
  // 等待当前主进程真正退出并释放 app.asar 句柄后再覆盖，失败自动重试避免卡死
  const script = [
    `$deadline = (Get-Date).AddSeconds(20)`,
    `while ((Get-Date) -lt $deadline) {`,
    `  if (-not (Get-Process -Id ${pid} -ErrorAction SilentlyContinue)) { break }`,
    `  Start-Sleep -Milliseconds 200`,
    `}`,
    `Start-Sleep -Milliseconds 300`,
    `$copied = $false`,
    `for ($i = 0; $i -lt 20; $i++) {`,
    `  try {`,
    `    ${copyCommand}`,
    `    $copied = $true`,
    `    break`,
    `  } catch {`,
    `    Start-Sleep -Milliseconds 500`,
    `  }`,
    `}`,
    `if ($copied) {`,
    `  Remove-Item -Path '${cleanupDir}' -Recurse -Force -ErrorAction SilentlyContinue`,
    `  Remove-Item -Path '${cleanupZip}' -Force -ErrorAction SilentlyContinue`,
    `}`,
    `Start-Process -FilePath '${exe}'`
  ].join('\r\n')

  const scriptPath = join(updateRoot, `apply-${version}.ps1`)
  rawFs.writeFileSync(scriptPath, `\ufeff${script}`, 'utf8')

  spawn('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', scriptPath], {
    detached: true,
    windowsHide: true,
    stdio: 'ignore'
  }).unref()

  isQuitting = true
  setTimeout(() => app.quit(), 250)
}

function setupUpdater(): void {
  if (updaterStarted) return
  updaterStarted = true
  if (!app.isPackaged) return

  // 首次检查由渲染层 UpdatePanel 发起；主进程只负责后续每 6 小时静默巡检，避免启动双重请求
  setInterval(
    () => {
      void checkForUpdates().catch(() => {
        /* 静默检查失败不打扰用户 */
      })
    },
    6 * 60 * 60 * 1000
  )
}

app.setAppUserModelId('com.gina.kugou-player')

const gotSingleInstanceLock = app.requestSingleInstanceLock()

if (!gotSingleInstanceLock) {
  app.quit()
} else {
  app.on('second-instance', () => {
    showMainWindow()
  })

  app.whenReady().then(() => {
    createWindow()
    createTray()
    setupUpdater()
    // 兜底：如果 ready-to-show 没有触发，也不能让 API 永远不启动。
    setTimeout(ensureApiServer, 1500)

    app.on('activate', () => {
      if (BrowserWindow.getAllWindows().length === 0) createWindow()
      else showMainWindow()
    })
  })
}

app.on('window-all-closed', () => {
  stopApiServer()
  if (process.platform !== 'darwin') app.quit()
})

app.on('before-quit', () => {
  isQuitting = true
  saveWindowState()
  tray?.destroy()
  tray = null
  stopApiServer()
})

ipcMain.handle('get-api-base', () => `http://127.0.0.1:${getApiPort()}`)

ipcMain.handle('window-minimize', () => {
  mainWindow?.minimize()
})

ipcMain.handle('window-maximize', () => {
  if (!mainWindow) return false
  if (mainWindow.isMaximized()) {
    mainWindow.unmaximize()
    return false
  }
  mainWindow.maximize()
  return true
})

ipcMain.handle('window-close', () => {
  mainWindow?.close()
})

ipcMain.handle('window-is-maximized', () => {
  return mainWindow?.isMaximized() ?? false
})

ipcMain.on('tray-state', (_event, payload: Partial<TrayPlaybackState>) => {
  trayPlayback = {
    title: String(payload?.title || ''),
    artist: String(payload?.artist || ''),
    playing: Boolean(payload?.playing),
    hasQueue: Boolean(payload?.hasQueue)
  }
  refreshTrayMenu()
})

ipcMain.handle('updater-version', () => app.getVersion())

ipcMain.handle('updater-check', async () => {
  if (!app.isPackaged) {
    return { state: 'error', message: '开发模式不检查更新，请使用安装包' }
  }
  try {
    await checkForUpdates()
    return { ok: true }
  } catch (error) {
    const message = error instanceof Error ? error.message : '检查更新失败'
    sendUpdaterStatus({ state: 'error', message })
    return { state: 'error', message }
  }
})

ipcMain.handle('updater-download', async () => {
  try {
    await downloadUpdate()
    return { ok: true }
  } catch (error) {
    const message = error instanceof Error ? error.message : '下载更新失败'
    sendUpdaterStatus({ state: 'error', message })
    return { state: 'error', message }
  }
})

ipcMain.handle('updater-install', () => {
  try {
    installUpdate()
    return { ok: true }
  } catch (error) {
    const message = error instanceof Error ? error.message : '安装更新失败'
    sendUpdaterStatus({ state: 'error', message })
    return { state: 'error', message }
  }
})
