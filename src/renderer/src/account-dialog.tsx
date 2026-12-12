import { useEffect, useState } from 'react'
import { CircleAlert, Headphones, LoaderCircle, LogOut, RefreshCw, X } from 'lucide-react'
import type { Account } from '../../shared/music'
import { Cover } from './components'
import { ModalDialog } from './modal-dialog'
import { errorText } from './view-helpers'

export function AccountDialog({ account, close, onAccount }: {
  account: Account | null
  close: () => void
  onAccount: (account: Account | null) => void
}) {
  const [version, setVersion] = useState(0)
  const [image, setImage] = useState('')
  const [message, setMessage] = useState('')
  const [phase, setPhase] = useState<'loading' | 'waiting' | 'scanned' | 'expired' | 'error'>('loading')
  const [busy, setBusy] = useState(false)
  const signedIn = account !== null

  useEffect(() => {
    if (signedIn) return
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
  }, [signedIn, version, close, onAccount])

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
      </div>
    </ModalDialog>
  )
}
