import { useEffect, useState } from 'react'
import { CircleAlert, Headphones, KeyRound, LoaderCircle, LogOut, QrCode, RefreshCw, Smartphone, X } from 'lucide-react'
import type { Account } from '../../shared/music'
import { Cover } from './components'
import { ModalDialog } from './modal-dialog'
import { errorText } from './view-helpers'

type LoginTab = 'qr' | 'sms' | 'cookie'

export function AccountDialog({ account, close, onAccount }: {
  account: Account | null
  close: () => void
  onAccount: (account: Account | null) => void
}) {
  const [tab, setTab] = useState<LoginTab>('qr')
  const [version, setVersion] = useState(0)
  const [image, setImage] = useState('')
  const [message, setMessage] = useState('')
  const [phase, setPhase] = useState<'loading' | 'waiting' | 'scanned' | 'expired' | 'error'>('loading')
  const [phone, setPhone] = useState('')
  const [captcha, setCaptcha] = useState('')
  const [cooldown, setCooldown] = useState(0)
  const [cookieText, setCookieText] = useState('')
  const [busy, setBusy] = useState(false)
  const signedIn = account !== null

  useEffect(() => {
    if (cooldown <= 0) return
    const timer = setTimeout(() => setCooldown(c => Math.max(0, c - 1)), 1000)
    return () => clearTimeout(timer)
  }, [cooldown])

  useEffect(() => {
    void version
    if (signedIn || tab !== 'qr') return
    let current = true
    let timer: ReturnType<typeof setTimeout> | undefined
    let qrId: string | undefined
    setPhase('loading')
    setImage('')
    setMessage('')
    const failure = (error: unknown) => {
      if (!current) return
      setPhase('error')
      setMessage(errorText(error))
    }
    const poll = async (id: string) => {
      try {
        const result = await window.music.checkLogin(id)
        if (!current) return
        if (result.status === 'authorized') {
          onAccount(result.account)
          close()
        } else {
          setPhase(result.status)
          if (result.status !== 'expired') timer = setTimeout(() => { void poll(id) }, 1800)
        }
      } catch (error) { failure(error) }
    }
    void window.music.beginLogin().then(qr => {
      if (!current) {
        void window.music.cancelLogin(qr.id).catch(() => {})
        return
      }
      qrId = qr.id
      setImage(qr.image)
      setPhase('waiting')
      timer = setTimeout(() => { void poll(qr.id) }, 1200)
    }, failure)
    return () => {
      current = false
      clearTimeout(timer)
      if (qrId) void window.music.cancelLogin(qrId).catch(() => {})
    }
  }, [signedIn, tab, version, close, onAccount])

  async function signOut() {
    setBusy(true)
    setMessage('')
    try {
      await window.music.logout()
      onAccount(null)
      close()
    } catch (error) {
      setMessage(errorText(error))
      setBusy(false)
    }
  }

  async function sendCode() {
    if (cooldown > 0 || busy) return
    setBusy(true)
    setMessage('')
    try {
      await window.music.sendSmsCaptcha(phone)
      setCooldown(60)
      setMessage('验证码已发送，请查收短信。')
    } catch (error) {
      setMessage(errorText(error))
    } finally {
      setBusy(false)
    }
  }

  async function submitSms() {
    if (busy) return
    setBusy(true)
    setMessage('')
    try {
      const next = await window.music.loginWithSms(phone, captcha)
      onAccount(next)
      close()
    } catch (error) {
      setMessage(errorText(error))
      setBusy(false)
    }
  }

  async function submitCookie() {
    if (busy) return
    setBusy(true)
    setMessage('')
    try {
      const next = await window.music.loginWithCookie(cookieText)
      onAccount(next)
      close()
    } catch (error) {
      setMessage(errorText(error))
      setBusy(false)
    }
  }

  return (
    <ModalDialog heading="account-heading" close={close}>
      <div className="dialog-content">
        <button className="icon-button modal-close" onClick={close} aria-label="关闭窗口" title="关闭窗口"><X size={20} /></button>
        {account ? <>
          <Cover url={account.avatar} className="account-avatar" />
          <h2 id="account-heading">{account.name}</h2>
          <button className="button secondary" disabled={busy} onClick={() => { void signOut() }}>
            <LogOut size={17} /> {busy ? '正在退出' : '退出登录'}
          </button>
          {message && <p role="alert">{message}</p>}
        </> : <>
          <Headphones size={27} className="dialog-icon" />
          <h2 id="account-heading">登录网易云音乐</h2>
          <div style={{ display: 'flex', gap: 6, width: '100%' }}>
            <button
              type="button"
              className={`button small ${tab === 'qr' ? 'primary' : 'secondary'}`}
              style={{ flex: 1 }}
              onClick={() => { setTab('qr'); setMessage('') }}
            >
              <QrCode size={14} /> 扫码
            </button>
            <button
              type="button"
              className={`button small ${tab === 'sms' ? 'primary' : 'secondary'}`}
              style={{ flex: 1 }}
              onClick={() => { setTab('sms'); setMessage('') }}
            >
              <Smartphone size={14} /> 验证码
            </button>
            <button
              type="button"
              className={`button small ${tab === 'cookie' ? 'primary' : 'secondary'}`}
              style={{ flex: 1 }}
              onClick={() => { setTab('cookie'); setMessage('') }}
            >
              <KeyRound size={14} /> Cookie
            </button>
          </div>

          {tab === 'qr' && <>
            <p>使用网易云音乐 App 扫描二维码</p>
            <div className="qr-box" aria-live="polite">
              {phase === 'loading' ? <LoaderCircle size={26} className="spin" />
                : phase === 'expired' || phase === 'error' ? <CircleAlert size={27} />
                : <img src={image} alt="网易云音乐登录二维码" />}
            </div>
            <p className="qr-message" role="status">
              {phase === 'scanned' ? '已扫码，请在手机上确认' : phase === 'expired' ? '二维码已过期'
                : phase === 'error' ? message : phase === 'loading' ? '正在生成二维码' : '等待扫码'}
            </p>
            {phase !== 'loading' && <button className="button secondary small" onClick={() => setVersion(version + 1)}>
              <RefreshCw size={15} /> 刷新二维码
            </button>}
          </>}

          {tab === 'sms' && <div style={{ display: 'grid', gap: 10, width: '100%' }}>
            <input
              className="dialog-input"
              type="tel"
              placeholder="输入 11 位中国大陆手机号"
              value={phone}
              onChange={event => setPhone(event.target.value)}
            />
            <div style={{ display: 'flex', gap: 8 }}>
              <input
                className="dialog-input"
                type="text"
                placeholder="短信验证码"
                value={captcha}
                onChange={event => setCaptcha(event.target.value)}
              />
              <button
                type="button"
                className="button secondary small"
                disabled={cooldown > 0 || busy}
                onClick={() => { void sendCode() }}
              >
                {cooldown > 0 ? `${cooldown}s` : '获取验证码'}
              </button>
            </div>
            <button
              type="button"
              className="button primary"
              disabled={busy || !phone.trim() || !captcha.trim()}
              onClick={() => { void submitSms() }}
            >
              {busy ? '正在登录…' : '验证码登录'}
            </button>
            {message && <p role="alert">{message}</p>}
          </div>}

          {tab === 'cookie' && <div style={{ display: 'grid', gap: 10, width: '100%' }}>
            <p>粘贴 MUSIC_U 值或完整网易云 Cookie</p>
            <textarea
              className="dialog-input"
              rows={4}
              style={{ padding: 10, resize: 'vertical' }}
              placeholder="MUSIC_U=..."
              value={cookieText}
              onChange={event => setCookieText(event.target.value)}
            />
            <button
              type="button"
              className="button primary"
              disabled={busy || !cookieText.trim()}
              onClick={() => { void submitCookie() }}
            >
              {busy ? '正在验证…' : '导入并登录'}
            </button>
            {message && <p role="alert">{message}</p>}
          </div>}
        </>}
      </div>
    </ModalDialog>
  )
}
