import { HeartHandshake, X } from 'lucide-react'
import { ModalDialog } from './modal-dialog'

export function SponsorDialog({ close }: { close: () => void }) {
  return (
    <ModalDialog heading="sponsor-heading" className="sponsor-dialog" close={close}>
      <div className="dialog-content sponsor-body">
        <button type="button" className="icon-button modal-close" onClick={close} aria-label="关闭窗口">
          <X size={20} />
        </button>
        <HeartHandshake size={30} className="dialog-icon" aria-hidden="true" />
        <h2 id="sponsor-heading">求赞助</h2>
        <p>如果油条音乐对你有帮助，欢迎扫码支持一下。你的支持会帮助项目持续维护。</p>
        <div className="sponsor-codes">
          <figure>
            <img src="./sponsor/support-qr-1.jpg" alt="赞助二维码一" />
            <figcaption>扫码支持</figcaption>
          </figure>
          <figure>
            <img src="./sponsor/support-qr-2.jpg" alt="赞助二维码二" />
            <figcaption>备用二维码</figcaption>
          </figure>
        </div>
        <small>感谢你的支持 ♥</small>
      </div>
    </ModalDialog>
  )
}
