export {}

interface TrayPlaybackState {
  title: string
  artist: string
  playing: boolean
  hasQueue: boolean
}

declare global {
  interface Window {
    kugou: {
      getApiBase: () => Promise<string>
      windowMinimize: () => Promise<void>
      windowMaximize: () => Promise<boolean>
      windowClose: () => Promise<void>
      windowIsMaximized: () => Promise<boolean>
      onWindowMaximized: (callback: (maximized: boolean) => void) => () => void
      updateTrayState: (state: TrayPlaybackState) => void
      onTrayControl: (callback: (action: 'toggle' | 'prev' | 'next') => void) => () => void
    }
  }
}
