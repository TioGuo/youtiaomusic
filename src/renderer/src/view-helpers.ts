export function errorText(reason: unknown): string {
  if (reason instanceof Error) return reason.message.replace(/^Error invoking remote method '[^']+': (?:Error: )?/, '')
  return '暂时无法完成操作，请重试。'
}

export function clockTime(seconds: number): string {
  const whole = Math.max(0, Math.floor(Number.isFinite(seconds) ? seconds : 0))
  const hours = Math.floor(whole / 3600)
  const minutes = String(Math.floor(whole / 60) % 60)
  const rest = String(whole % 60).padStart(2, '0')
  return hours ? [hours, minutes.padStart(2, '0'), rest].join(':') : minutes + ':' + rest
}
