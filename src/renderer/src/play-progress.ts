export interface PlayProgressOptions<T> {
  onSettle?: (payload: T, playedMs: number) => void
  now?: () => number
}

export interface PlayProgress<T> {
  load: (durationSec: number, payload: T | null, playing: boolean) => void
  setPlaying: (playing: boolean) => void
  rearm: () => void
  end: () => void
  reset: () => void
  elapsedMs: () => number
}

export function createPlayProgress<T>(options: PlayProgressOptions<T>): PlayProgress<T> {
  const clock = options.now ?? (() => Date.now())
  let payload: T | null = null
  let playedMs = 0
  let playSince: number | null = null

  const elapsedMs = (): number => playedMs + (playSince !== null ? Math.max(0, clock() - playSince) : 0)

  const settle = (): void => {
    if (playSince !== null) {
      playedMs += Math.max(0, clock() - playSince)
      playSince = null
    }
    if (payload !== null) options.onSettle?.(payload, playedMs)
  }

  const clear = (): void => {
    payload = null
    playedMs = 0
    playSince = null
  }

  return {
    load(_durationSec, nextPayload, playing) {
      settle()
      clear()
      payload = nextPayload
      playSince = nextPayload !== null && playing ? clock() : null
    },
    setPlaying(playing) {
      if (payload === null) return
      if (playing) {
        if (playSince === null) playSince = clock()
      } else if (playSince !== null) {
        playedMs += Math.max(0, clock() - playSince)
        playSince = null
      }
    },
    rearm() {
      if (payload === null) return
      const wasPlaying = playSince !== null
      settle()
      playedMs = 0
      playSince = wasPlaying ? clock() : null
    },
    end() {
      settle()
      clear()
    },
    reset: clear,
    elapsedMs,
  }
}
