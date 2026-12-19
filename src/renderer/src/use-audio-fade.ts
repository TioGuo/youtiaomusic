import { useCallback, useEffect, useRef, useState, type MutableRefObject } from 'react'
import { clampFadeSeconds, easeFade } from './player-logic'
import { readFadeEnabled, readFadeSeconds, readVolume, saveFadeEnabled, saveFadeSeconds, saveVolume } from './player-prefs'

interface VolumeTarget {
  setVolume(level: number): void
}

interface UseAudioFadeOptions {
  audio: HTMLAudioElement
  autoMix: boolean
  shouldPlay: MutableRefObject<boolean>
  onVolumeChange: (level: number) => void
}

export function useAudioFade({ audio, autoMix, shouldPlay, onVolumeChange }: UseAudioFadeOptions) {
  const [volume, setVolume] = useState(readVolume)
  const [muted, setMuted] = useState(false)
  const [fadePreference, setFadePreference] = useState(readFadeEnabled)
  const fadeEnabled = autoMix || fadePreference
  const [fadeSeconds, setFadeSecondsState] = useState(readFadeSeconds)

  const volumeRef = useRef(volume)
  const mutedRef = useRef(muted)
  const fadeEnabledRef = useRef(fadeEnabled)
  const fadeSecondsRef = useRef(fadeSeconds)
  const rampGain = useRef(1)
  const tailGain = useRef(1)
  const fadeFrame = useRef<number | null>(null)
  const pendingFadeInMs = useRef(0)
  const onVolumeRef = useRef(onVolumeChange)
  onVolumeRef.current = onVolumeChange

  const applyAudioVolume = useCallback(() => {
    const level = mutedRef.current ? 0 : Math.max(0, Math.min(1, volumeRef.current * rampGain.current * tailGain.current))
    audio.volume = level
    audio.muted = mutedRef.current
    onVolumeRef.current(level)
  }, [audio])

  const cancelFade = useCallback(() => {
    if (fadeFrame.current !== null) {
      cancelAnimationFrame(fadeFrame.current)
      fadeFrame.current = null
    }
  }, [])

  const animateRamp = useCallback((from: number, to: number, durationMs: number, onDone?: () => void) => {
    cancelFade()
    if (!fadeEnabledRef.current || durationMs <= 0) {
      rampGain.current = to
      applyAudioVolume()
      onDone?.()
      return
    }
    rampGain.current = from
    applyAudioVolume()
    const startedAt = performance.now()
    const step = (now: number) => {
      const progress = Math.max(0, Math.min(1, (now - startedAt) / durationMs))
      rampGain.current = from + (to - from) * easeFade(progress)
      applyAudioVolume()
      if (progress < 1) {
        fadeFrame.current = requestAnimationFrame(step)
      } else {
        fadeFrame.current = null
        rampGain.current = to
        applyAudioVolume()
        onDone?.()
      }
    }
    fadeFrame.current = requestAnimationFrame(step)
  }, [applyAudioVolume, cancelFade])

  const resetFade = useCallback(() => {
    cancelFade()
    pendingFadeInMs.current = 0
    rampGain.current = 1
    tailGain.current = 1
    applyAudioVolume()
  }, [applyAudioVolume, cancelFade])

  useEffect(() => {
    fadeEnabledRef.current = fadeEnabled
    if (!fadeEnabled) {
      cancelFade()
      if (!shouldPlay.current) audio.pause()
      pendingFadeInMs.current = 0
      rampGain.current = 1
      tailGain.current = 1
      applyAudioVolume()
    }
  }, [audio, fadeEnabled, cancelFade, applyAudioVolume, shouldPlay])

  useEffect(() => {
    volumeRef.current = volume
    mutedRef.current = muted
    applyAudioVolume()
    saveVolume(volume)
  }, [applyAudioVolume, muted, volume])

  function setFadeEnabled(next: boolean) {
    if (autoMix) return
    setFadePreference(next)
    saveFadeEnabled(next)
  }

  function setFadeSeconds(next: number) {
    const clamped = clampFadeSeconds(next)
    fadeSecondsRef.current = clamped
    setFadeSecondsState(clamped)
    saveFadeSeconds(clamped)
  }

  const toggleMute = useCallback(() => setMuted(value => !value), [])

  return {
    volume,
    muted,
    mutedRef,
    fadeEnabled,
    fadeEnabledRef,
    fadeSeconds,
    fadeSecondsRef,
    rampGain,
    tailGain,
    pendingFadeInMs,
    setVolume,
    toggleMute,
    setFadeEnabled,
    setFadeSeconds,
    applyAudioVolume,
    cancelFade,
    animateRamp,
    resetFade,
  }
}

export type { VolumeTarget }
