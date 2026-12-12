import { useEffect, useRef, type ReactNode } from 'react'

export function ModalDialog({ heading, className, busy = false, close, children }: {
  heading: string
  className?: string
  busy?: boolean
  close: () => void
  children: ReactNode
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => element?.close()
  }, [])

  return (
    <dialog className={className ? 'account-dialog ' + className : 'account-dialog'} ref={dialog} aria-labelledby={heading}
      onCancel={event => {
        event.preventDefault()
        if (!busy) close()
      }}
      onClick={event => { if (!busy && event.target === event.currentTarget) close() }}>
      {children}
    </dialog>
  )
}
