import { useEffect, useState } from 'react'

const HOLD_MS = 1480
const REDUCED_HOLD_MS = 320
const EXIT_MS = 380

const LETTERS = [
  { x: 0, d: 'M3.5 24 L19 58 M36 24 L17 65 Q12 76 4 76' },
  { x: 47, d: 'M36 41 A15.5 17 0 1 1 5 41 A15.5 17 0 1 1 36 41' },
  { x: 94, d: 'M5 24 V43 Q5 58 19 58 Q35 58 35 41 M35 24 V57' },
  { x: 140, d: 'M10 11 V46 Q10 60 24 57 M2 25 H23' },
  { x: 174, d: 'M6 24 V57', dot: true },
  { x: 192, d: 'M36 41 A15.5 17 0 1 1 5 41 A15.5 17 0 1 1 36 41 M36 24 V57' },
  { x: 239, d: 'M36 41 A15.5 17 0 1 1 5 41 A15.5 17 0 1 1 36 41' },
  { x: 286, d: 'M29 28 C20 20 6 24 6 32 C6 44 30 38 30 49 C30 59 14 61 5 54' },
  { x: 327, d: 'M10 11 V46 Q10 60 24 57 M2 25 H23' },
  { x: 361, d: 'M5 24 V43 Q5 58 19 58 Q35 58 35 41 M35 24 V57' },
  { x: 407, d: 'M36 41 A15.5 17 0 1 1 5 41 A15.5 17 0 1 1 36 41 M36 5 V57' },
  { x: 454, d: 'M6 24 V57', dot: true },
  { x: 472, d: 'M36 41 A15.5 17 0 1 1 5 41 A15.5 17 0 1 1 36 41' },
]

export function LaunchSplash({ onDone }: { onDone: () => void }) {
  const [exiting, setExiting] = useState(false)

  useEffect(() => {
    const reduced = typeof window !== 'undefined' && typeof window.matchMedia === 'function'
      && window.matchMedia('(prefers-reduced-motion: reduce)').matches
    const hold = reduced ? REDUCED_HOLD_MS : HOLD_MS
    const beginExit = () => setExiting(true)
    const holdTimer = window.setTimeout(beginExit, hold)
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape' || event.key === 'Enter' || event.code === 'Space') {
        event.preventDefault()
        beginExit()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => {
      window.clearTimeout(holdTimer)
      window.removeEventListener('keydown', onKey)
    }
  }, [])

  useEffect(() => {
    if (!exiting) return
    const reduced = typeof window !== 'undefined' && typeof window.matchMedia === 'function'
      && window.matchMedia('(prefers-reduced-motion: reduce)').matches
    const id = window.setTimeout(onDone, reduced ? 160 : EXIT_MS)
    return () => window.clearTimeout(id)
  }, [exiting, onDone])

  return (
    <div
      className={'launch-splash' + (exiting ? ' is-exiting' : '')}
      role="presentation"
      onClick={() => setExiting(true)}
    >
      <div className="launch-splash-glow" aria-hidden="true" />
      <div className="launch-splash-stage">
        <div className="launch-splash-emblem" aria-hidden="true">
          <span className="launch-splash-ring ring-a" />
          <span className="launch-splash-ring ring-b" />
          <div className="launch-splash-icon-wrap">
            <img className="launch-splash-icon" src="./app-icon.png" alt="" width={92} height={92} />
            <span className="launch-splash-sheen" />
          </div>
        </div>
        <div className="launch-splash-title-row">
          <span className="launch-splash-title">油条音乐</span>
          <span className="launch-splash-eq" aria-hidden="true">
            <i /><i /><i /><i />
          </span>
        </div>
        <svg className="launch-splash-signature" viewBox="0 0 688 136" role="img" aria-label="youtiaostudio">
          <g transform="translate(9 6)">
            <g fill="none" strokeWidth="25" strokeLinecap="round" strokeLinejoin="round">
              <path className="splash-ear" d="M15 39 L21 26 Q26 15 31 26 L44 54" />
              <path className="splash-tail" d="M95 21 L65 85 Q54 108 26 99" />
            </g>
          </g>
          <g transform="translate(153 27)" strokeLinejoin="round" strokeLinecap="round" strokeWidth="10" fill="none" stroke="currentColor">
            {LETTERS.map((item, idx) => (
              <g key={item.x} transform={`translate(${item.x} 0)`}>
                <g className="splash-letter" style={{ animationDelay: `${0.40 + idx * 0.036}s` }}>
                  <path d={item.d} />
                  {item.dot && (
                    <circle
                      className="splash-seed"
                      cx="6"
                      cy="8"
                      r="5.9"
                      fill="#F4A323"
                      stroke="none"
                      style={{ animationDelay: `${0.40 + idx * 0.036 + 0.16}s` }}
                    />
                  )}
                </g>
              </g>
            ))}
          </g>
        </svg>
      </div>
    </div>
  )
}
