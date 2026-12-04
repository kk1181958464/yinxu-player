import { registerPlugin, type PluginListenerHandle } from '@capacitor/core'

export type NativeAudioStatus = {
  currentTime: number
  duration: number
  playing: boolean
  hasPlayer?: boolean
  trackId?: string
  index?: number
  hash?: string
}

export type NativeAudioError = {
  message?: string
}

export type NativeTrackPayload = {
  id: string
  index: number
  hash: string
  url?: string
  urls: string[]
  title: string
  artist: string
  cover: string
  duration: number
}

export interface NativeAudioPlugin {
  play(options: {
    id?: string
    index?: number
    hash?: string
    url: string
    urls?: string[]
    volume?: number
    muted?: boolean
    title?: string
    artist?: string
    cover?: string
    duration?: number
  }): Promise<void>
  setUpcomingTracks(options: { tracks: NativeTrackPayload[] }): Promise<void>
  setRepeatOne(options: { enabled: boolean }): Promise<void>
  pause(): Promise<void>
  resume(): Promise<{ resumed?: boolean } | void>
  /** release=true 时同时结束前台服务和锁屏/蓝牙媒体会话；transitioning=true 时保持缓冲态 */
  stop(options?: { release?: boolean; transitioning?: boolean }): Promise<void>
  seek(options: { time: number }): Promise<void>
  setVolume(options: { volume: number; muted?: boolean }): Promise<void>
  getStatus(): Promise<NativeAudioStatus>
  addListener(
    eventName:
      | 'timeupdate'
      | 'playing'
      | 'paused'
      | 'ended'
      | 'error'
      | 'trackAdvanced'
      | 'mediaControl',
    listenerFunc: (
      event: NativeAudioStatus &
        NativeAudioError & { action?: string; position?: number }
    ) => void
  ): Promise<PluginListenerHandle>
}

export const NativeAudio = registerPlugin<NativeAudioPlugin>('NativeAudio')
