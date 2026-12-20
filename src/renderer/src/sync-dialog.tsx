import { useEffect, useState } from 'react'
import {
  ArrowRightLeft,
  Check,
  ChevronDown,
  Copy,
  Laptop,
  Pause,
  Play,
  Radio,
  RefreshCw,
  SkipBack,
  SkipForward,
  Smartphone,
  Unplug,
  Wifi,
  X,
} from 'lucide-react'
import {
  estimateRoomPositionMs,
  generateSyncRoomCode,
  type SyncDiscoveredHost,
  type SyncPlatform,
} from '../../shared/sync'
import { Cover } from './components'
import { ModalDialog } from './modal-dialog'
import { loadSavedRelayUrl, type SyncController } from './use-sync'
import { errorText } from './view-helpers'

function platformLabel(platform?: SyncPlatform) {
  if (platform === 'harmony') return '鸿蒙'
  if (platform === 'android') return 'Android'
  if (platform === 'ios') return 'iOS'
  return '桌面端'
}

function formatClock(ms: number) {
  const sec = Math.max(0, Math.floor(ms / 1000))
  const m = Math.floor(sec / 60)
  const s = sec % 60
  return `${m}:${String(s).padStart(2, '0')}`
}

export function SyncDialog({ sync, notify, close }: {
  sync: SyncController
  notify: (message: string) => void
  close: () => void
}) {
  const { status } = sync
  const [relayUrl, setRelayUrl] = useState(loadSavedRelayUrl)
  const [roomCode, setRoomCode] = useState(() => status.roomCode || generateSyncRoomCode())
  const [allowLanQuickJoin, setAllowLanQuickJoin] = useState(status.allowLanQuickJoin)
  const [joinTarget, setJoinTarget] = useState('')
  const [joinCode, setJoinCode] = useState('')
  const [showAdvanced, setShowAdvanced] = useState(false)
  const [busy, setBusy] = useState(false)
  const [copied, setCopied] = useState(false)
  const [nowMs, setNowMs] = useState(() => Date.now())

  useEffect(() => {
    void window.music.syncStartDiscovery().catch(() => {})
  }, [])

  useEffect(() => {
    if (status.role !== 'client' || !status.remoteState?.playing) return
    const timer = window.setInterval(() => setNowMs(Date.now()), 400)
    return () => window.clearInterval(timer)
  }, [status.role, status.remoteState?.playing])

  async function onToggleHost(enable: boolean) {
    setBusy(true)
    try {
      if (enable) {
        const next = await sync.startHost({ roomCode, relayUrl, allowLanQuickJoin })
        setRoomCode(next.roomCode)
      } else {
        await sync.stop()
      }
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusy(false)
    }
  }

  async function onQuickJoin(host: SyncDiscoveredHost) {
    if (!host.quickToken) {
      setJoinTarget(host.wsUrl)
      setShowAdvanced(true)
      notify(`已填入 ${host.hostName}，请输入配对码`)
      return
    }
    setBusy(true)
    try {
      await sync.join({ target: host.wsUrl, roomCode: host.quickToken, listenTogether: false })
      notify(`正在连接 ${host.hostName}…`)
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusy(false)
    }
  }

  async function onManualJoin() {
    if (!joinTarget.trim()) {
      notify('请输入局域网地址、中继地址或粘贴配对口令')
      return
    }
    setBusy(true)
    try {
      await sync.join({ target: joinTarget, roomCode: joinCode, listenTogether: false })
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusy(false)
    }
  }

  function copyText(text: string, label: string) {
    void navigator.clipboard.writeText(text).then(() => {
      setCopied(true)
      notify(`已复制${label}`)
      window.setTimeout(() => setCopied(false), 1800)
    }, reason => notify(errorText(reason)))
  }

  const remote = status.remoteState
  const livePosMs = remote ? estimateRoomPositionMs(remote, nowMs, status.clockOffsetMs) : 0
  const remoteDurMs = remote?.track?.durationMs ?? 0
  const isHost = status.role === 'host'
  const isClient = status.role === 'client' && (status.connected || status.connecting)

  return (
    <ModalDialog heading="sync-heading" className="settings-dialog sync-dialog" close={close}>
      <div className="dialog-content settings-body">
        <button type="button" className="icon-button modal-close" onClick={close} aria-label="关闭窗口">
          <X size={20} />
        </button>
        <h2 id="sync-heading" className="sync-title">
          <Radio size={20} /> 多端协同播放
        </h2>

        {isClient ? (
          <section className="settings-group">
            <div className="sync-card">
              <div className="sync-badge-row">
                <span className={'sync-live-dot' + (status.connected ? '' : ' is-warn')} />
                <strong>{status.connected ? `已连接 · ${status.hostName || status.hostUrl}` : '正在连接主设备…'}</strong>
                {status.connected && status.rttMs > 0 && <span className="sync-pill">{status.rttMs} ms</span>}
              </div>

              {remote?.track ? (
                <div className="sync-now-playing">
                  <Cover url={remote.track.cover} size={128} />
                  <div className="sync-track-meta">
                    <strong>{remote.track.title}</strong>
                    <span>{remote.track.artists}</span>
                    <div className="sync-progress-row">
                      <span>{formatClock(livePosMs)}</span>
                      <div className="sync-progress-bar">
                        <div style={{ width: `${remoteDurMs > 0 ? Math.min(100, (livePosMs * 100) / remoteDurMs) : 0}%` }} />
                      </div>
                      <span>{formatClock(remoteDurMs)}</span>
                    </div>
                  </div>
                  <div className="sync-transport">
                    <button type="button" className="icon-button" aria-label="上一首"
                      onClick={() => void sync.sendCommand({ action: 'prev' })}><SkipBack size={17} /></button>
                    <button type="button" className="icon-button" aria-label={remote.playing ? '暂停' : '播放'}
                      onClick={() => void sync.sendCommand({ action: 'toggle' })}>
                      {remote.playing ? <Pause size={18} /> : <Play size={18} />}
                    </button>
                    <button type="button" className="icon-button" aria-label="下一首"
                      onClick={() => void sync.sendCommand({ action: 'next' })}><SkipForward size={17} /></button>
                  </div>
                </div>
              ) : (
                <p className="sync-empty">主设备当前未播放歌曲，直接在本机点歌即可控制对方播放。</p>
              )}

              <div className="settings-segment sync-mode-seg" role="group" aria-label="听歌模式">
                <button type="button" aria-pressed={!status.listenTogether}
                  onClick={() => { if (status.listenTogether) void sync.setListenTogether(false) }}>
                  纯遥控（对方出声）
                </button>
                <button type="button" aria-pressed={status.listenTogether}
                  onClick={() => { if (!status.listenTogether) void sync.setListenTogether(true) }}>
                  一起听（本机同步出声）
                </button>
              </div>

              {status.error && <p className="sync-error">{status.error}</p>}

              <div className="sync-actions">
                <button type="button" className="button primary small" onClick={() => void sync.handoffToLocal()}>
                  <ArrowRightLeft size={14} /> 接力到本机播
                </button>
                <button type="button" className="button secondary small" onClick={() => void sync.leaveKeepPlaying()}>
                  退出独立续播
                </button>
                <button type="button" className="button secondary small" onClick={() => void sync.stop()}>
                  <Unplug size={14} /> 断开
                </button>
              </div>
            </div>
          </section>
        ) : (
          <>
            <section className="settings-group">
              <div className="sync-section-head">
                <h3>附近设备（同 Wi-Fi 一键连）</h3>
                <button type="button" className="icon-button" title="重新扫描附近设备" aria-label="重新扫描"
                  onClick={() => void window.music.syncStartDiscovery().catch(() => {})}>
                  <RefreshCw size={14} />
                </button>
              </div>

              {status.discovered.length > 0 ? (
                <ul className="sync-peer-list">
                  {status.discovered.map(host => (
                    <li key={host.hostId} className="is-clickable sync-device-row" onClick={() => void onQuickJoin(host)}>
                      {host.platform === 'desktop' ? <Laptop size={18} /> : <Smartphone size={18} />}
                      <div className="sync-device-copy">
                        <span className="sync-peer-name">{host.hostName}</span>
                        <span className="sync-device-sub">
                          {platformLabel(host.platform)} · {host.trackTitle ? `正在播：${host.trackTitle}` : host.address}
                        </span>
                      </div>
                      <span className="sync-connect-pill">{host.quickToken ? '一键连接' : '输码连接'}</span>
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="sync-empty sync-hint-row">
                  <Wifi size={14} /> 正在自动发现同 Wi-Fi 下开启广播的手机或电脑…
                </p>
              )}
            </section>

            <section className="settings-group">
              <div className="sync-card">
                <div className="settings-row">
                  <div className="settings-copy">
                    <strong>本机协同广播（让手机连过来）</strong>
                    <span>{isHost ? `已开启 · ${status.peers.length} 台设备在线` : '开启后手机可一键发现、扫码直连或双向控播'}</span>
                  </div>
                  <button type="button" role="switch" disabled={busy}
                    className={'settings-switch' + (isHost ? ' is-on' : '')}
                    aria-checked={isHost}
                    onClick={() => void onToggleHost(!isHost)}>
                    <span />
                  </button>
                </div>

                {isHost && (
                  <div className="sync-host-expand">
                    <div className="sync-qr-row">
                      {status.shareQr && (
                        <div className="sync-qr-frame">
                          <img src={status.shareQr} alt="手机扫码加入协同" width={118} height={118} />
                        </div>
                      )}
                      <div className="sync-qr-side">
                        <span className="sync-label">同 Wi-Fi 手机点一键连接，或直接扫码</span>
                        <div className="sync-code">{status.roomCode.slice(0, 3)} {status.roomCode.slice(3)}</div>
                        <button type="button" className="button secondary small"
                          onClick={() => copyText(status.shareLink, '配对口令')}>
                          {copied ? <Check size={14} /> : <Copy size={14} />} 复制配对口令
                        </button>
                      </div>
                    </div>

                    {status.peers.length > 0 && (
                      <ul className="sync-peer-list">
                        {status.peers.map(peer => (
                          <li key={peer.id}>
                            {peer.platform === 'desktop' ? <Laptop size={15} /> : <Smartphone size={15} />}
                            <span className="sync-peer-name">{peer.name}</span>
                            <span className="sync-tag">{platformLabel(peer.platform)}</span>
                            <span className={'sync-tag' + (peer.listenTogether ? ' is-accent' : '')}>
                              {peer.listenTogether ? '一起听' : '遥控中'}
                            </span>
                          </li>
                        ))}
                      </ul>
                    )}
                  </div>
                )}
              </div>
            </section>

            <section className="settings-group">
              <button type="button" className="sync-disclosure" aria-expanded={showAdvanced}
                onClick={() => setShowAdvanced(v => !v)}>
                <span>手动连接 / 5G 远程中继 / 安全选项</span>
                <ChevronDown size={15} className={showAdvanced ? 'is-open' : ''} />
              </button>

              {showAdvanced && (
                <div className="sync-card sync-advanced">
                  <div className="settings-row">
                    <div className="settings-copy">
                      <strong>同 Wi-Fi 免输配对码一键连</strong>
                      <span>关闭后局域网连接也必须输入 6 位配对码（适合公共 Wi-Fi）</span>
                    </div>
                    <button type="button" role="switch"
                      className={'settings-switch' + (allowLanQuickJoin ? ' is-on' : '')}
                      aria-checked={allowLanQuickJoin}
                      onClick={() => {
                        const nextVal = !allowLanQuickJoin
                        setAllowLanQuickJoin(nextVal)
                        if (isHost) void sync.startHost({ roomCode, relayUrl, allowLanQuickJoin: nextVal })
                      }}>
                      <span />
                    </button>
                  </div>

                  <label className="sync-field">
                    <span>自定义 5G 远程中继（可选，出门用）</span>
                    <input value={relayUrl} placeholder="wss://sync.example.com/relay"
                      onChange={e => setRelayUrl(e.currentTarget.value)} />
                  </label>

                  <label className="sync-field">
                    <span>手动加入地址或配对口令</span>
                    <input value={joinTarget} placeholder="192.168.1.x:41826 或粘贴 youtiaosync://..."
                      onChange={e => setJoinTarget(e.currentTarget.value)} />
                  </label>

                  <div className="sync-inline-input">
                    <input className="sync-code-input" value={joinCode} maxLength={16} placeholder="6 位配对码（口令已含可留空）"
                      onChange={e => setJoinCode(e.currentTarget.value)} />
                    <button type="button" className="button primary small" disabled={busy} onClick={() => void onManualJoin()}>
                      加入
                    </button>
                  </div>

                  {status.error && <p className="sync-error">{status.error}</p>}
                </div>
              )}
            </section>
          </>
        )}
      </div>
    </ModalDialog>
  )
}
