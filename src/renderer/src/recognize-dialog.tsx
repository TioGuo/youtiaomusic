import { useCallback, useEffect, useRef, useState, type ChangeEvent, type CSSProperties } from 'react'
import { AudioWaveform, FileAudio, LoaderCircle, Mic, MonitorSpeaker, Play, Plus, Square, X } from 'lucide-react'
import type { RecognizedTrack } from '../../shared/music'
import { mixToMono, pickBestWindow, RECOGNIZE_SAMPLE_RATE, RECOGNIZE_WINDOW_SECONDS, resampleMono, signalLevel } from './audio-capture'
import { Cover } from './components'
import { ModalDialog } from './modal-dialog'
import type { Player } from './player'
import { clockTime, errorText } from './view-helpers'

type CaptureSource = 'system' | 'mic' | 'file'
type Phase = 'idle' | 'listening' | 'matching' | 'matched' | 'empty' | 'error'

const MAX_LISTEN_SECONDS = 12
const CHECKPOINTS = [3, 6, 9, 12]

interface CaptureHandle {
  stream: MediaStream
  context: AudioContext
  processor: ScriptProcessorNode
  source: MediaStreamAudioSourceNode
  silence: GainNode
}

function concatSamples(chunks: Float32Array[], totalLength: number): Float32Array {
  const joined = new Float32Array(totalLength)
  let offset = 0
  for (const chunk of chunks) {
    const room = totalLength - offset
    if (room <= 0) break
    joined.set(chunk.length <= room ? chunk : chunk.subarray(0, room), offset)
    offset += Math.min(chunk.length, room)
  }
  return joined
}

function captureErrorMessage(source: CaptureSource, reason: unknown): string {
  if (reason instanceof DOMException) {
    if (reason.name === 'NotAllowedError' || reason.name === 'PermissionDeniedError') {
      return source === 'mic' ? '未获得麦克风权限，请检查系统隐私设置。' : '无法捕获电脑声音，请稍后重试。'
    }
    if (reason.name === 'NotFoundError') {
      return source === 'mic' ? '未检测到可用的麦克风设备。' : '未检测到可用的系统音频输出。'
    }
    if (reason.name === 'NotReadableError') {
      return source === 'mic' ? '麦克风正被其他程序占用。' : '系统音频采集被占用，请重试。'
    }
  }
  return errorText(reason)
}

export function RecognizeDialog({ player, notify, close }: {
  player: Player
  notify: (message: string) => void
  close: () => void
}) {
  const [source, setSource] = useState<CaptureSource>('system')
  const [phase, setPhase] = useState<Phase>('idle')
  const [elapsed, setElapsed] = useState(0)
  const [level, setLevel] = useState(0)
  const [results, setResults] = useState<RecognizedTrack[]>([])
  const [message, setMessage] = useState('')
  const fileInput = useRef<HTMLInputElement>(null)
  const captureRef = useRef<CaptureHandle | null>(null)
  const sessionId = useRef(0)

  const stopCapture = useCallback(() => {
    const active = captureRef.current
    captureRef.current = null
    if (!active) return
    active.processor.onaudioprocess = null
    try { active.source.disconnect() } catch { /* ignore */ }
    try { active.processor.disconnect() } catch { /* ignore */ }
    try { active.silence.disconnect() } catch { /* ignore */ }
    for (const track of active.stream.getTracks()) track.stop()
    void active.context.close().catch(() => {})
  }, [])

  useEffect(() => () => {
    sessionId.current++
    stopCapture()
  }, [stopCapture])

  function reset(nextSource?: CaptureSource) {
    sessionId.current++
    stopCapture()
    if (nextSource) setSource(nextSource)
    setPhase('idle')
    setElapsed(0)
    setLevel(0)
    setResults([])
    setMessage('')
  }

  async function openStream(kind: 'system' | 'mic'): Promise<MediaStream> {
    if (kind === 'mic') {
      return navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: false, autoGainControl: false, noiseSuppression: false },
      })
    }
    const stream = await navigator.mediaDevices.getDisplayMedia({ video: true, audio: true })
    for (const videoTrack of stream.getVideoTracks()) videoTrack.stop()
    if (!stream.getAudioTracks().length) {
      for (const track of stream.getTracks()) track.stop()
      throw new Error('未能采集到电脑声音，请确认系统存在音频输出设备。')
    }
    return stream
  }

  async function startListening(kind: 'system' | 'mic') {
    const run = ++sessionId.current
    stopCapture()
    setPhase('listening')
    setElapsed(0)
    setLevel(0)
    setResults([])
    setMessage('')
    try {
      const stream = await openStream(kind)
      if (sessionId.current !== run) {
        for (const track of stream.getTracks()) track.stop()
        return
      }
      const context = new AudioContext({ sampleRate: RECOGNIZE_SAMPLE_RATE })
      if (context.state === 'suspended') await context.resume()
      const input = context.createMediaStreamSource(stream)
      const processor = context.createScriptProcessor(2048, 1, 1)
      // 静音输出节点用于驱动音频采集回调，避免把采集声音回放到扬声器。
      const silence = context.createGain()
      silence.gain.value = 0
      input.connect(processor)
      processor.connect(silence)
      silence.connect(context.destination)
      captureRef.current = { stream, context, processor, source: input, silence }

      const chunks: Float32Array[] = []
      let totalSamples = 0
      let nextCheckpoint = 0
      let maxSignal = 0
      let inFlight = false
      let lastError = ''

      const tryMatch = async (windowSeconds: number, finalAttempt: boolean) => {
        if (inFlight || sessionId.current !== run) return
        inFlight = true
        if (finalAttempt) {
          stopCapture()
          setPhase('matching')
        }
        try {
          const all = concatSamples(chunks, totalSamples)
          const windowLength = windowSeconds * RECOGNIZE_SAMPLE_RATE
          const slice = all.length > windowLength ? all.subarray(all.length - windowLength) : all
          const matched = await window.music.recognizeAudio(slice, windowSeconds)
          if (sessionId.current !== run) return
          if (matched.length) {
            stopCapture()
            setLevel(0)
            setResults(matched)
            setPhase('matched')
            return
          }
          if (finalAttempt) {
            setLevel(0)
            setPhase('empty')
            setMessage(maxSignal < 0.015
              ? '未检测到明显声音，请确认音乐正在播放或切换音源。'
              : '未识别到匹配歌曲，请换一段副歌或提高音量后重试。')
          }
        } catch (reason) {
          if (sessionId.current !== run) return
          lastError = errorText(reason)
          if (finalAttempt) {
            stopCapture()
            setLevel(0)
            setPhase('error')
            setMessage(lastError)
          }
        } finally {
          inFlight = false
        }
      }

      processor.onaudioprocess = event => {
        if (sessionId.current !== run) return
        const mono = resampleMono(
          Float32Array.from(event.inputBuffer.getChannelData(0)),
          context.sampleRate,
          RECOGNIZE_SAMPLE_RATE,
        )
        chunks.push(mono)
        totalSamples += mono.length
        const currentLevel = signalLevel(mono)
        if (currentLevel > maxSignal) maxSignal = currentLevel
        setLevel(currentLevel)
        const seconds = Math.min(MAX_LISTEN_SECONDS, totalSamples / RECOGNIZE_SAMPLE_RATE)
        setElapsed(seconds)

        if (nextCheckpoint < CHECKPOINTS.length && seconds >= CHECKPOINTS[nextCheckpoint]) {
          const checkpoint = CHECKPOINTS[nextCheckpoint++]
          const finalAttempt = checkpoint >= MAX_LISTEN_SECONDS
          const windowSeconds = checkpoint >= 6 ? 6 : RECOGNIZE_WINDOW_SECONDS
          void tryMatch(windowSeconds, finalAttempt)
        }
      }
    } catch (reason) {
      if (sessionId.current !== run) return
      stopCapture()
      setPhase('error')
      setMessage(captureErrorMessage(kind, reason))
    }
  }

  async function recognizeFile(event: ChangeEvent<HTMLInputElement>) {
    const file = event.currentTarget.files?.[0]
    event.currentTarget.value = ''
    if (!file) return
    const run = ++sessionId.current
    stopCapture()
    setPhase('matching')
    setResults([])
    setMessage('正在解析「' + file.name + '」…')
    let context: AudioContext | undefined
    try {
      const buffer = await file.arrayBuffer()
      context = new AudioContext()
      const decoded = await context.decodeAudioData(buffer)
      if (sessionId.current !== run) return
      const channels = Array.from({ length: decoded.numberOfChannels }, (_, index) => decoded.getChannelData(index))
      const mono = mixToMono(channels)
      const resampled = resampleMono(mono, decoded.sampleRate, RECOGNIZE_SAMPLE_RATE)
      const segment = pickBestWindow(resampled, RECOGNIZE_WINDOW_SECONDS)
      const durationSeconds = Math.max(2, Math.min(RECOGNIZE_WINDOW_SECONDS, Math.round(segment.length / RECOGNIZE_SAMPLE_RATE)))
      if (segment.length < 2 * RECOGNIZE_SAMPLE_RATE) {
        setPhase('empty')
        setMessage('音频时长不足 2 秒，无法识别。')
        return
      }
      const matched = await window.music.recognizeAudio(segment, durationSeconds)
      if (sessionId.current !== run) return
      if (matched.length) {
        setResults(matched)
        setPhase('matched')
        setMessage('')
      } else {
        setPhase('empty')
        setMessage('未识别到匹配歌曲，可尝试清晰度更高的音频片段。')
      }
    } catch (reason) {
      if (sessionId.current !== run) return
      setPhase('error')
      setMessage(errorText(reason))
    } finally {
      void context?.close().catch(() => {})
    }
  }

  function playMatch(index: number) {
    player.playList(results.map(item => item.track), index, [], '听歌识曲')
    close()
  }

  const listening = phase === 'listening'
  const matching = phase === 'matching'
  const orbStyle = { '--audio-level': String(level.toFixed(3)) } as CSSProperties

  return (
    <ModalDialog heading="recognize-heading" className="recognize-dialog" close={close}>
      <div className="dialog-content recognize-body">
        <button type="button" className="icon-button modal-close" onClick={close} aria-label="关闭窗口">
          <X size={20} />
        </button>
        <h2 id="recognize-heading">听歌识曲</h2>
        <div className="recognize-sources" role="tablist" aria-label="识别音源">
          <button type="button" role="tab" aria-selected={source === 'system'}
            onClick={() => reset('system')}><MonitorSpeaker size={15} /> 电脑声音</button>
          <button type="button" role="tab" aria-selected={source === 'mic'}
            onClick={() => reset('mic')}><Mic size={15} /> 麦克风</button>
          <button type="button" role="tab" aria-selected={source === 'file'}
            onClick={() => reset('file')}><FileAudio size={15} /> 音频文件</button>
        </div>

        {source === 'file' ? (
          <div className="recognize-stage">
            <input ref={fileInput} type="file" accept="audio/*" hidden onChange={event => { void recognizeFile(event) }} />
            <button type="button" className={'recognize-orb' + (matching ? ' is-active' : '')}
              disabled={matching} onClick={() => fileInput.current?.click()} aria-label="选择音频文件识别">
              {matching ? <LoaderCircle size={30} className="spin" /> : <FileAudio size={30} />}
            </button>
            <p className="recognize-status" role="status">
              {matching ? message : phase === 'matched' ? '已找到 ' + results.length + ' 首匹配歌曲'
                : phase === 'empty' || phase === 'error' ? message : '选择本地音频文件进行识别'}
            </p>
            <button type="button" className="button secondary small" disabled={matching}
              onClick={() => fileInput.current?.click()}>
              选择音频文件
            </button>
          </div>
        ) : (
          <div className="recognize-stage">
            <button type="button"
              className={'recognize-orb' + (listening || matching ? ' is-active' : '')}
              style={orbStyle}
              disabled={matching}
              aria-label={listening ? '停止识别' : '开始听歌识曲'}
              onClick={() => listening ? reset() : void startListening(source)}>
              {matching ? <LoaderCircle size={30} className="spin" />
                : listening ? <Square size={22} fill="currentColor" />
                  : <AudioWaveform size={32} />}
            </button>
            <p className="recognize-status" role="status">
              {listening ? '正在聆听' + (source === 'system' ? '电脑声音' : '麦克风') + '… ' + Math.floor(elapsed) + 's / ' + MAX_LISTEN_SECONDS + 's'
                : matching ? '正在比对曲库…'
                  : phase === 'matched' ? '已找到 ' + results.length + ' 首匹配歌曲'
                    : phase === 'empty' || phase === 'error' ? message
                      : source === 'system' ? '点击开始识别当前电脑正在播放的音乐' : '点击开始通过麦克风识别周围的音乐'}
            </p>
          </div>
        )}

        {results.length > 0 && (
          <div className="recognize-results" aria-label="识别结果">
            {results.map((item, index) => (
              <div className="queued-track recognize-item" key={item.track.id}>
                <button type="button" className="queued-main" onClick={() => playMatch(index)}
                  aria-label={'播放 ' + item.track.title}>
                  <Cover url={item.track.cover} />
                  <span>
                    <strong>{item.track.title}</strong>
                    <small>
                      {item.track.artists.map(artist => artist.name).join(' / ') || '未知艺人'}
                      {item.track.album ? ' · ' + item.track.album : ''}
                      {item.startTimeMs > 0 ? ' · 约 ' + clockTime(item.startTimeMs / 1000) + ' 处' : ''}
                    </small>
                  </span>
                </button>
                <button type="button" className="icon-button" title="播放" aria-label={'播放 ' + item.track.title}
                  onClick={() => playMatch(index)}><Play size={15} fill="currentColor" /></button>
                <button type="button" className="icon-button" title="添加到队列" aria-label={'添加到队列 ' + item.track.title}
                  onClick={() => {
                    player.enqueue(item.track)
                    notify('已将「' + item.track.title + '」加入队列')
                  }}><Plus size={16} /></button>
              </div>
            ))}
          </div>
        )}
      </div>
    </ModalDialog>
  )
}
