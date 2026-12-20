import { useEffect, useState } from 'react'
import {
  ArrowRightLeft,
  Check,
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
  Volume2,
  Wifi,
  X,
} from 'lucide-react'
import { estimateRoomPositionMs, generateSyncRoomCode, type SyncPlatform } from '../../shared/sync'
import { Cover } from './components'
import { ModalDialog } from './modal-dialog'
import { loadSavedRelayUrl, type SyncController } from './use-sync'
import { errorText } from './view-helpers'

function platformLabel(platform: SyncPlatform) {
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
  const [tab, setTab] = useState<'host' | 'join'>(status.role === 'client' ? 'join' : 'host')
  const [relayUrl, setRelayUrl] = useState(loadSavedRelayUrl)
  const [roomCode, setRoomCode] = useState(() => status.roomCode || generateSyncRoomCode())
  const [joinTarget, setJoinTarget] = useState('')
  const [joinCode, setJoinCode] = useState('')
  const [joinListen, setJoinListen] = useState(false)
  const [busy, setBusy] = useState(false)
  const [copied, setCopied] = useState(false)
  const [nowMs, setNowMs] = useState(() => Date.now())

  useEffect(() => {
    void window.music.syncStartDiscovery().catch(() => {})
    return () => { void window.music.syncStopDiscovery().catch(() => {}) }
  }, [])

  useEffect(() => {
    if (status.role !== 'client' || !status.remoteState?.playing) return
    const timer = window.setInterval(() => setNowMs(Date.now()), 500)
    return () => window.clearInterval(timer)
  }, [status.role, status.remoteState?.playing])

  async function onStartHost() {
    setBusy(true)
    try {
      const next = await sync.startHost({ roomCode, relayUrl })
      setRoomCode(next.roomCode)
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusy(false)
    }
  }

  async function onJoin() {
    if (!joinTarget.trim()) {
      notify('请输入局域网地址、中继地址或粘贴配对口令')
      return
    }
    setBusy(true)
    try {
      await sync.join({ target: joinTarget, roomCode: joinCode, listenTogether: joinListen })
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

  return (
    <ModalDialog heading="sync-heading" className="settings-dialog sync-dialog" close={close}>
      <div className="dialog-content settings-body">
        <button type="button" className="icon-button modal-close" onClick={close} aria-label="关闭窗口">
          <X size={20} />
        </button>
        <h2 id="sync-heading" className="sync-title">
          <Radio size={20} /> 多端协同播放
        </h2>

        <div className="settings-segment" role="tablist" aria-label="协同模式">
          <button type="button" role="tab" aria-pressed={tab === 'host'} onClick={() => setTab('host')}>
            发起协同（本机主控）
          </button>
          <button type="button" role="tab" aria-pressed={tab === 'join'} onClick={() => setTab('join')}>
            加入其他设备
          </button>
        </div>

        {tab === 'host' ? (
          <section className="settings-group">
            <h3>作为主设备广播播放</h3>
            {status.role === 'host' ? (
              <div className="sync-card">
                <div className="sync-badge-row">
                  <span className="sync-live-dot" />
                  <strong>正在广播 · {status.hostName}</strong>
                  <span className="sync-pill">{status.peers.length} 台设备在线</span>
                </div>
                <div className="sync-qr-row">
                  {status.shareQr && (
                    <div className="sync-qr-frame">
                      <img src={status.shareQr} alt="手机扫码加入协同" width={132} height={132} />
                    </div>
                  )}
                  <div className="sync-qr-side">
                    <span className="sync-label">手机端打开「多端协同」点「扫码加入」</span>
                    <div className="sync-code">{status.roomCode.slice(0, 3)} {status.roomCode.slice(3)}</div>
                    <button type="button" className="button secondary small"
                      onClick={() => copyText(status.shareLink, '配对口令')}>
                      {copied ? <Check size={14} /> : <Copy size={14} />} 复制配对口令
                    </button>
                  </div>
                </div>
                <div className="sync-meta-line">
                  <Wifi size={14} />
                  <span>局域网地址：{status.hostUrl}</span>
                </div>
                {status.relayUrl && (
                  <div className="sync-meta-line">
                    <Radio size={14} />
                    <span>远程中继：{status.relayUrl}</span>
                  </div>
                )}

                <div className="sync-peers">
                  <span className="sync-label">已加入的设备</span>
                  {status.peers.length === 0 ? (
                    <p className="sync-empty">同 Wi-Fi 下打开手机端「多端协同」会自动发现本机，输入配对码即可连入。</p>
                  ) : (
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

                <div className="sync-actions">
                  <button type="button" className="button secondary" onClick={() => void sync.stop()}>
                    <Unplug size={15} /> 停止广播
                  </button>
                </div>
              </div>
            ) : (
              <div className="sync-form">
                <label className="sync-field">
                  <span>6 位配对码</span>
                  <div className="sync-inline-input">
                    <input value={roomCode} maxLength={12} placeholder="例如 482913"
                      onChange={e => setRoomCode(e.currentTarget.value)} />
                    <button type="button" className="icon-button" title="随机换一个"
                      onClick={() => setRoomCode(generateSyncRoomCode())}>
                      <RefreshCw size={15} />
                    </button>
                  </div>
                </label>
                <label className="sync-field">
                  <span>自定义中继地址（可选，出门 5G 远程连本机用）</span>
                  <input value={relayUrl} placeholder="留空仅局域网直连；例如 wss://sync.example.com/relay"
                    onChange={e => setRelayUrl(e.currentTarget.value)} />
                </label>
                <button type="button" className="button primary" disabled={busy} onClick={() => void onStartHost()}>
                  <Radio size={15} /> {busy ? '正在开启…' : '开启本机协同广播'}
                </button>
              </div>
            )}
          </section>
        ) : (
          <section className="settings-group">
            <h3>{status.role === 'client' && status.connected ? `已连接到 ${status.hostName}` : '连接局域网或远程主设备'}</h3>
            {status.role === 'client' && (status.connected || status.connecting) ? (
              <div className="sync-card">
                <div className="sync-badge-row">
                  <span className={'sync-live-dot' + (status.connected ? '' : ' is-warn')} />
                  <strong>{status.connected ? `已连接 · ${status.hostName || status.hostUrl}` : '正在连接主机…'}</strong>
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
                  <p className="sync-empty">主机当前未播放歌曲</p>
                )}

                <div className="settings-row">
                  <div className="settings-copy">
                    <strong><Volume2 size={14} /> 本机同步出声（一起听）</strong>
                    <span>开启后本机同步拉流并与主设备对齐进度，关闭则为纯遥控</span>
                  </div>
                  <button type="button" role="switch"
                    className={'settings-switch' + (status.listenTogether ? ' is-on' : '')}
                    aria-checked={status.listenTogether}
                    onClick={() => void sync.setListenTogether(!status.listenTogether)}>
                    <span />
                  </button>
                </div>

                <div className="sync-actions">
                  <button type="button" className="button primary small" onClick={() => void sync.handoffToLocal()}>
                    <ArrowRightLeft size={14} /> 接力到本机
                  </button>
                  <button type="button" className="button secondary small" onClick={() => void sync.leaveKeepPlaying()}>
                    退出并独立续播
                  </button>
                  <button type="button" className="button secondary small" onClick={() => void sync.stop()}>
                    <Unplug size={14} /> 断开
                  </button>
                </div>
              </div>
            ) : (
              <div className="sync-form">
                {status.discovered.length > 0 && (
                  <div className="sync-discovered">
                    <span className="sync-label">局域网发现的设备（点击填入）</span>
                    <ul className="sync-peer-list">
                      {status.discovered.map(host => (
                        <li key={host.hostId} className="is-clickable"
                          onClick={() => setJoinTarget(host.wsUrl)}>
                          <Wifi size={15} />
                          <span className="sync-peer-name">{host.hostName}</span>
                          <span className="sync-tag">{host.trackTitle || host.address}</span>
                        </li>
                      ))}
                    </ul>
                  </div>
                )}
                <label className="sync-field">
                  <span>主设备地址 / 自定义中继地址 / 配对口令</span>
                  <input value={joinTarget} placeholder="192.168.1.x:41826 或粘贴 youtiaosync://..."
                    onChange={e => setJoinTarget(e.currentTarget.value)} />
                </label>
                <label className="sync-field">
                  <span>配对码（若粘贴了完整配对口令可留空）</span>
                  <input value={joinCode} maxLength={16} placeholder="6 位配对码"
                    onChange={e => setJoinCode(e.currentTarget.value)} />
                </label>
                <label className="sync-checkbox">
                  <input type="checkbox" checked={joinListen} onChange={e => setJoinListen(e.currentTarget.checked)} />
                  <span>加入后同时开启「本机同步出声（一起听）」</span>
                </label>
                {status.error && <p className="sync-error">{status.error}</p>}
                <button type="button" className="button primary" disabled={busy} onClick={() => void onJoin()}>
                  <Wifi size={15} /> {busy ? '连接中…' : '加入协同'}
                </button>
              </div>
            )}
          </section>
        )}
      </div>
    </ModalDialog>
  )
}
