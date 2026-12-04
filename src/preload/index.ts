import { contextBridge, ipcRenderer } from 'electron'

contextBridge.exposeInMainWorld('kugou', {
  getApiBase: (): Promise<string> => ipcRenderer.invoke('get-api-base'),
  windowMinimize: (): Promise<void> => ipcRenderer.invoke('window-minimize'),
  windowMaximize: (): Promise<boolean> => ipcRenderer.invoke('window-maximize'),
  windowClose: (): Promise<void> => ipcRenderer.invoke('window-close'),
  windowIsMaximized: (): Promise<boolean> => ipcRenderer.invoke('window-is-maximized'),
  onWindowMaximized: (callback: (maximized: boolean) => void): (() => void) => {
    const listener = (_event: Electron.IpcRendererEvent, maximized: boolean): void => {
      callback(Boolean(maximized))
    }
    ipcRenderer.on('window-maximized', listener)
    return () => ipcRenderer.removeListener('window-maximized', listener)
  },
  updateTrayState: (state: {
    title: string
    artist: string
    playing: boolean
    hasQueue: boolean
  }): void => {
    ipcRenderer.send('tray-state', state)
  },
  onTrayControl: (callback: (action: 'toggle' | 'prev' | 'next') => void): (() => void) => {
    const listener = (
      _event: Electron.IpcRendererEvent,
      action: 'toggle' | 'prev' | 'next'
    ): void => {
      callback(action)
    }
    ipcRenderer.on('tray-control', listener)
    return () => ipcRenderer.removeListener('tray-control', listener)
  },
  updater: {
    version: (): Promise<string> => ipcRenderer.invoke('updater-version'),
    check: (): Promise<unknown> => ipcRenderer.invoke('updater-check'),
    download: (): Promise<unknown> => ipcRenderer.invoke('updater-download'),
    install: (): Promise<unknown> => ipcRenderer.invoke('updater-install'),
    onStatus: (callback: (status: Record<string, unknown>) => void): (() => void) => {
      const listener = (_event: Electron.IpcRendererEvent, status: Record<string, unknown>): void => {
        callback(status)
      }
      ipcRenderer.on('updater-status', listener)
      return () => ipcRenderer.removeListener('updater-status', listener)
    }
  }
})
