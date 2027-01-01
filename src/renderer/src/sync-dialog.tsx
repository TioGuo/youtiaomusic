import { useEffect, useState } from 'react'
import {
  Check,
  ChevronDown,
  Copy,
  Laptop,
  MonitorSpeaker,
  RefreshCw,
  Smartphone,
  Unplug,
  Volume2,
  Wifi,
  X,
} from 'lucide-react'
import {
  generateSyncRoomCode,
  type SyncDiscoveredHost,
  type SyncPlatform,
} from '../../shared/sync'
import { ModalDialog } from './modal-dialog'
import type { SyncController } from './use-sync'
import { errorText } from './view-helpers'

function platformLabel(platform?: SyncPlatform) {
  if (platform === 'harmony') return '鸿蒙'
  if (platform === 'android') return 'Android'
  if (platform === 'ios') return 'iOS'
  return '桌面端'
}

export function SyncDialog({ sync, notify, close }: {
  sync: SyncController
  notify: (message: string) => void
  close: () => void
}) {
  const { status } = sync
  const [roomCode, setRoomCode] = useState(() => status.roomCode || generateSyncRoomCode())
  const [allowLanQuickJoin, setAllowLanQuickJoin] = useState(status.allowLanQuickJoin)
  useEffect(() => {
    setAllowLanQuickJoin(status.allowLanQuickJoin)
  }, [status.allowLanQuickJoin])
  const [joinTarget, setJoinTarget] = useState('')
  const [joinCode, setJoinCode] = useState('')
  const [showAdvanced, setShowAdvanced] = useState(false)
  const [busy, setBusy] = useState(false)
  const [copied, setCopied] = useState(false)

  useEffect(() => {
    void window.music.syncStartDiscovery().catch(() => {})
  }, [])

  const isClient = status.role === 'client' && (status.connected || status.connecting)
  const activeRemoteUrl = isClient ? status.hostUrl : ''

  async function onPickThisDevice() {
    if (!isClient) {
      close()
      return
    }
    setBusy(true)
    try {
      await sync.handoffToLocal()
      close()
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusy(false)
    }
  }

  async function onInviteRemoteDevice(host: SyncDiscoveredHost) {
    setBusy(true)
    try {
      await sync.inviteDevice(host, false)
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusy(false)
    }
  }

  async function onPickRemoteDevice(host: SyncDiscoveredHost) {
    if (isClient && host.wsUrl === activeRemoteUrl) {
      close()
      return
    }
    if (!host.quickToken) {
      setJoinTarget(host.wsUrl)
      setShowAdvanced(true)
      notify(`已填入 ${host.hostName}，请输入 6 位配对码`)
      return
    }
    setBusy(true)
    try {
      await sync.switchToDevice(host)
      close()
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusy(false)
    }
  }

  async function onToggleDiscoverable(enable: boolean) {
    setBusy(true)
    try {
      if (enable) {
        const next = await sync.startHost({ roomCode, allowLanQuickJoin })
        setRoomCode(next.roomCode)
      } else {
        await sync.stop(false)
      }
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusy(false)
    }
  }

  async function onManualJoin() {
    if (!joinTarget.trim()) {
      notify('请输入局域网地址或粘贴配对口令')
      return
    }
    setBusy(true)
    try {
      const next = await sync.join({ target: joinTarget, roomCode: joinCode, listenTogether: false })
      if (!next.error) close()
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

  const localPlayingTitle = sync.effectivePlayer.selected?.title
  const currentHostLabel = isClient ? (status.hostName || '其他设备') : '此电脑'

  // Merge LAN-discovered hosts + connected peers (excluding self!) + active remote host
  const selfUrl = status.localHostUrl
  const selfId = status.localHostId
  const deviceMap = new Map<string, SyncDiscoveredHost>()
  for (const h of status.discovered) {
    if (h.hostId === selfId || (selfUrl && h.wsUrl === selfUrl)) continue
    deviceMap.set(h.wsUrl, h)
  }
  for (const p of status.peers) {
    if (!p.hostUrl || p.id === selfId || (selfUrl && p.hostUrl === selfUrl)) continue
    if (!deviceMap.has(p.hostUrl)) {
      deviceMap.set(p.hostUrl, {
        hostId: p.id,
        hostName: p.name,
        platform: p.platform,
        address: p.hostUrl,
        port: 41826,
        wsUrl: p.hostUrl,
        quickToken: p.quickToken || '',
        trackTitle: p.listenTogether ? '一起听中' : '已连接',
        playing: false,
        lastSeenMs: Date.now(),
      })
    }
  }
  if (isClient && activeRemoteUrl && activeRemoteUrl !== selfUrl && !deviceMap.has(activeRemoteUrl)) {
    deviceMap.set(activeRemoteUrl, {
      hostId: 'active-remote',
      hostName: status.hostName || activeRemoteUrl,
      platform: 'harmony',
      address: activeRemoteUrl,
      port: 41826,
      wsUrl: activeRemoteUrl,
      quickToken: status.roomCode,
      trackTitle: status.remoteState?.track?.title || '',
      playing: status.remoteState?.playing || false,
      lastSeenMs: Date.now(),
    })
  }
  const allRemoteDevices = Array.from(deviceMap.values())

  return (
    <ModalDialog heading="sync-heading" className="settings-dialog sync-dialog" close={close}>
      <div className="dialog-content settings-body">
        <button type="button" className="icon-button modal-close" onClick={close} aria-label="关闭窗口">
          <X size={20} />
        </button>

        <div className="sync-header">
          <h2 id="sync-heading" className="sync-title">
            <MonitorSpeaker size={20} /> 选择播放设备
          </h2>
          <span className="sync-subtitle">
            当前主设备：<strong>{currentHostLabel}</strong>
            {isClient && status.rttMs > 0 ? ` · ${status.rttMs} ms` : ''}
          </span>
        </div>

        <section className="settings-group">
          <div className="sync-section-head">
            <h3>可用设备（点击即可切换主设备）</h3>
            <button type="button" className="icon-button" title="刷新附近设备" aria-label="刷新附近设备"
              onClick={() => void window.music.syncStartDiscovery().catch(() => {})}>
              <RefreshCw size={14} />
            </button>
          </div>

          <ul className="sync-peer-list sync-device-list">
            <li
              className={'is-clickable sync-device-row' + (!isClient ? ' is-active-device' : '')}
              onClick={() => void onPickThisDevice()}
            >
              <Laptop size={20} className="sync-device-icon" />
              <div className="sync-device-copy">
                <span className="sync-peer-name">此电脑（本机）</span>
                <span className="sync-device-sub">
                  {!isClient
                    ? (localPlayingTitle ? `正在播放：${localPlayingTitle}` : '准备就绪')
                    : '点击将当前播放切回此电脑'}
                </span>
              </div>
              {!isClient ? (
                <span className="sync-active-badge"><Volume2 size={13} /> 当前主设备</span>
              ) : (
                <span className="sync-switch-hint">切回本机</span>
              )}
            </li>

            {allRemoteDevices.map(host => {
              const active = isClient && host.wsUrl === activeRemoteUrl
              const sameAccount = Boolean(status.accountTag && host.accountTag && status.accountTag === host.accountTag)
              const alreadyPeer = !isClient && status.peers.some(p => p.hostUrl === host.wsUrl)
              return (
                <li
                  key={host.hostId}
                  className={'is-clickable sync-device-row' + (active ? ' is-active-device' : '')}
                  onClick={() => void onPickRemoteDevice(host)}
                >
                  {host.platform === 'desktop'
                    ? <Laptop size={20} className="sync-device-icon" />
                    : <Smartphone size={20} className="sync-device-icon" />}
                  <div className="sync-device-copy">
                    <span className="sync-peer-name">
                      {host.hostName}
                      {sameAccount && <span className="sync-tag">同账号</span>}
                    </span>
                    <span className="sync-device-sub">
                      {platformLabel(host.platform)} · {host.trackTitle ? `正在播：${host.trackTitle}` : (active ? '已连接' : '同 Wi-Fi 待命')}
                    </span>
                  </div>
                  {active ? (
                    <span className="sync-active-badge"><Volume2 size={13} /> 当前主设备</span>
                  ) : (
                    <div className="sync-row-actions">
                      {alreadyPeer ? (
                        <span className="sync-active-badge">已协同</span>
                      ) : sameAccount ? (
                        <button
                          type="button"
                          className="sync-connect-pill"
                          disabled={busy}
                          onClick={event => {
                            event.stopPropagation()
                            void onInviteRemoteDevice(host)
                          }}
                        >
                          拉入协同
                        </button>
                      ) : null}
                      <span className="sync-switch-hint">{host.quickToken ? '设为主设备' : '输码连接'}</span>
                    </div>
                  )}
                </li>
              )
            })}
          </ul>

          {allRemoteDevices.length === 0 && (
            <p className="sync-empty sync-hint-row">
              <Wifi size={14} /> 同一 Wi-Fi 下打开手机端油条音乐，会自动出现在这里，点一下即可切换。
            </p>
          )}
        </section>

        {isClient && (
          <section className="settings-group">
            <div className="sync-card">
              <div className="settings-segment sync-mode-seg" role="group" aria-label="输出模式">
                <button type="button" aria-pressed={!status.listenTogether}
                  onClick={() => { if (status.listenTogether) void sync.setListenTogether(false) }}>
                  仅主设备出声（遥控）
                </button>
                <button type="button" aria-pressed={status.listenTogether}
                  onClick={() => { if (!status.listenTogether) void sync.setListenTogether(true) }}>
                  多端一起听（本机也出声）
                </button>
              </div>
              {status.error && <p className="sync-error">{status.error}</p>}
              <div className="sync-actions">
                <button type="button" className="button secondary small" onClick={() => void sync.leaveKeepPlaying()}>
                  退出并本机独立续播
                </button>
                <button type="button" className="button secondary small" onClick={() => void sync.stop(true)}>
                  <Unplug size={14} /> 断开连接
                </button>
              </div>
            </div>
          </section>
        )}

        {status.peers.length > 0 && !isClient && (
          <section className="settings-group">
            <h3>正在协同的设备</h3>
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
          </section>
        )}

        <section className="settings-group">
          <button type="button" className="sync-disclosure" aria-expanded={showAdvanced}
            onClick={() => setShowAdvanced(v => !v)}>
            <span>二维码配对 / 局域网设置</span>
            <ChevronDown size={15} className={showAdvanced ? 'is-open' : ''} />
          </button>

          {showAdvanced && (
            <div className="sync-card sync-advanced">
              <div className="settings-row">
                <div className="settings-copy">
                  <strong>允许同 Wi-Fi 设备发现本机</strong>
                  <span>开启后手机端无需手动开广播即可直接看到此电脑</span>
                </div>
                <button type="button" role="switch" disabled={busy}
                  className={'settings-switch' + (status.localHostReady ? ' is-on' : '')}
                  aria-checked={status.localHostReady}
                  onClick={() => void onToggleDiscoverable(!status.localHostReady)}>
                  <span />
                </button>
              </div>

              <div className="settings-row">
                <div className="settings-copy">
                  <strong>同 Wi-Fi 免输配对码一键切换</strong>
                  <span>公共 Wi-Fi 可关闭此项，切换时需输入 6 位配对码</span>
                </div>
                <button type="button" role="switch"
                  className={'settings-switch' + (allowLanQuickJoin ? ' is-on' : '')}
                  aria-checked={allowLanQuickJoin}
                  onClick={() => {
                    const nextVal = !allowLanQuickJoin
                    setAllowLanQuickJoin(nextVal)
                    if (status.localHostReady) void sync.startHost({ roomCode, allowLanQuickJoin: nextVal })
                  }}>
                  <span />
                </button>
              </div>

              {status.localHostReady && status.shareQr && (
                <div className="sync-qr-row">
                  <div className="sync-qr-frame">
                    <img src={status.shareQr} alt="手机扫码加入协同" width={108} height={108} />
                  </div>
                  <div className="sync-qr-side">
                    <span className="sync-label">若路由器隔离广播，可手机扫码直连</span>
                    <div className="sync-code">{status.roomCode.slice(0, 3)} {status.roomCode.slice(3)}</div>
                    <button type="button" className="button secondary small"
                      onClick={() => copyText(status.shareLink, '配对口令')}>
                      {copied ? <Check size={14} /> : <Copy size={14} />} 复制配对口令
                    </button>
                  </div>
                </div>
              )}

              <label className="sync-field">
                <span>局域网地址 / 配对口令</span>
                <input value={joinTarget} placeholder="192.168.1.x:41826 或粘贴 youtiaosync://..."
                  onChange={e => setJoinTarget(e.currentTarget.value)} />
              </label>

              <div className="sync-inline-input">
                <input className="sync-code-input" value={joinCode} maxLength={16} placeholder="6 位配对码（口令已含可留空）"
                  onChange={e => setJoinCode(e.currentTarget.value)} />
                <button type="button" className="button primary small" disabled={busy} onClick={() => void onManualJoin()}>
                  连接
                </button>
              </div>

              {status.error && <p className="sync-error">{status.error}</p>}
            </div>
          )}
        </section>
      </div>
    </ModalDialog>
  )
}
